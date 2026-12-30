import Foundation
import AVFoundation
import AppKit

struct Issue: LocalizedError {
    var errorDescription:String?
    init(_ reason:String){ errorDescription=reason }
}
struct Clip {
    let url:URL
    let width,height:Int
    let duration:Double
    let fps:String
    let rate:Double
    let copyAudio:Bool
    let photo:Photo?
    var isPhoto:Bool { photo != nil }
    init(_ file: URL) throws {
        if Photo.accepts(file) {
            let p=try Photo(file)
            photo=p;url=file;width=p.width;height=p.height;duration=0;fps="";rate=0;copyAudio=false
            return
        }
        photo=nil
        let a=AVURLAsset(url:file)
        guard let t=a.tracks(withMediaType:.video).first else{throw Issue("Choose a readable MP4, MOV or M4V video.")}
        let size=t.naturalSize.applying(t.preferredTransform)
        width=Int(abs(size.width).rounded()); height=Int(abs(size.height).rounded())
        duration=a.duration.seconds
        rate=Double(t.nominalFrameRate)
        guard duration.isFinite,duration>0,rate.isFinite,rate>0,width>=100,height>=100,width%2==0,height%2==0 else {throw Issue("Use a video with even dimensions, a fixed frame rate and a valid duration.")}
        let rates=[24000,30000,60000,120000]
        if let r=rates.first(where:{ abs(Double(t.nominalFrameRate)-Double($0)/1001)<0.005 }){fps="\(r)/1001"}else{ fps=String(rate) }
        url=file
        copyAudio=a.tracks(withMediaType:.audio).first?.formatDescriptions.contains(where:{CMFormatDescriptionGetMediaSubType($0 as! CMFormatDescription)==kAudioFormatMPEG4AAC}) ?? false
    }
    var short:Int{min(width,height)}
    var maxBox:Int{min(320,short-4)}
    var start:Box {
        if isPhoto {
            let side=Double(min(maxBox,short>2400 ? 252:160))
            return Box.make(Double(width)-side/2-2,Double(height)-side/2-2,side,self)
        }
        let n=min(maxBox,max(42,Int((Double(short)/9).rounded())))
        return Box.make(Double(width)-Double(short)/6,Double(height)-Double(short)/6,Double(n),self)
    }
}
struct Box:Equatable {
    let x,y,w:Int
    var midX:Double{Double(x+w/2)}
    var midY:Double{Double(y+w/2)}
    static func make(_ cx:Double,_ cy:Double,_ width:Double,_ video:Clip)->Box{
        let n=min(video.maxBox,max(24,Int((width/4).rounded())*4))
        if video.isPhoto {
            let x=min(video.width-n,max(0,Int(cx.rounded())-n/2))
            let y=min(video.height-n,max(0,Int(cy.rounded())-n/2))
            return Box(x:x,y:y,w:n)
        }
        func pos(_ c:Double,_ limit:Int)->Int{min(limit-n-2,max(2,Int(((c-Double(n)/2)/2).rounded())*2))}
        return Box(x:pos(cx,video.width),y:pos(cy,video.height),w:n)
    }
    var crop:String{"crop=\(w):\(w):\(x):\(y)"}
}
func resource(_ file:String)->URL{Bundle.main.bundleURL.appendingPathComponent("Contents/"+file)}
let tool=resource("Helpers/ffmpeg")
let pattern:[Float] = {
    guard let d=try? Data(contentsOf:resource("Resources/Star.bin")),d.count==160000 else{return []}
    return d.withUnsafeBytes {Array($0.bindMemory(to:Float.self))}
}()
func args(_ c:Clip,_ at:Double)->[String]{
    ["-ss",String(min(max(0,c.duration-1.1/c.rate),max(0,at))),"-i",c.url.path]
}
func runTool(_ options:[String],input:Data?=nil)throws->Data{
    let p=Process(),output=Pipe(),feed=Pipe()
    p.executableURL=tool;p.arguments=["-loglevel","error","-nostdin"]+options
    p.standardOutput=output;p.standardError=FileHandle.nullDevice
    if input != nil { p.standardInput=feed } else { p.standardInput=FileHandle.nullDevice }
    try p.run()
    if let d=input {
        DispatchQueue.global().async{
            try? feed.fileHandleForWriting.write(contentsOf:d)
            try? feed.fileHandleForWriting.close()
        }
    }
    let data=output.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus==0,!data.isEmpty else{throw Issue("Could not decode the requested frame. Try a different time or video.")}
    return data
}
let still=["-frames:v","1","-c:v","png","-f","image2pipe","pipe:1"]
func frame(_ c:Clip,_ t:Double)throws->Data{
    if let p=c.photo {return try p.preview()}
    return try runTool(args(c,t)+["-vf","scale=w='min(iw,1920)':h='min(ih,1920)':force_original_aspect_ratio=decrease"]+still)
}
func raw(_ b:Box,_ rate:String)->[String]{
 ["-f","rawvideo","-pixel_format","yuv420p","-video_size","\(b.w)x\(b.w)","-framerate",rate,"-i","pipe:0"]
}
func patch(_ data:inout Data,_ w:Int,_ fit:[Float]){
    data.withUnsafeMutableBytes{ (buf:UnsafeMutableRawBufferPointer) in
        clean(buf.bindMemory(to:UInt8.self).baseAddress!,Int32(w),pattern,fit)
    }
}
struct Detail {
    let input,output:Data
    var fit:[Float]
    let box:Box
    let time:Double
    var photoPatch:Data?=nil
}
func analyze(_ c:Clip,_ t:Double,_ b:Box,_ strength:Double,_ fill:Bool)throws->Detail{
    guard pattern.count==40000 else{throw Issue("Missing reference mask. Restore the complete app bundle.")}
    if let p=c.photo {return try p.analyze(b,strength,fill)}
    var part=try runTool(args(c,t)+["-vf",b.crop,"-frames:v","1","-pix_fmt","yuv420p","-f","rawvideo","pipe:1"])
    guard part.count==b.w*b.w*3/2 else{throw Issue("The selection could not be read.")}
    let prev=try runTool(raw(b,"1")+still,input:part)
    var fit=[Float](repeating:0,count:5)
    // Use the same initial sample for every timeline position to keep the edge fit stable.
    var post=Data()
    if fill {
        post=try runTool(args(c,t)+["-vf",fillFilter(b)+","+b.crop]+still)
        fit=[]
    } else {
        var sample=part
        if t>0,let start=try? runTool(args(c,0)+["-vf",b.crop,"-frames:v","1","-pix_fmt","yuv420p","-f","rawvideo","pipe:1"]),start.count==part.count{sample=start}
        func findStar(_ pixels:Data)->Bool { pixels.withUnsafeBytes{ (d:UnsafeRawBufferPointer) in
            locate(d.bindMemory(to:UInt8.self).baseAddress!,Int32(b.w),pattern,&fit)==1
        }}
        if findStar(sample) || (t>0 && findStar(part)) {
            let usual=Float(c.short)/15
            if abs(fit[2]-usual)<=1.5 {fit[2]=usual.rounded()}
            let standard=c.start
            let sx=Float(standard.midX)-Float(b.x),sy=Float(standard.midY)-Float(b.y)
            if abs(fit[0]-sx)<=1,abs(fit[1]-sy)<=1,abs(fit[2]-usual)<1 {fit[0]=sx;fit[1]=sy}
            fit[4]=Float(strength)
            patch(&part,b.w,fit)
            post=try runTool(raw(b,"1")+still,input:part)
        }else{fit=[]}
    }
    return Detail(input:prev,output:post,fit:fit,box:b,time:t)
}
func fillFilter(_ b:Box)->String{"delogo=x=\(b.x+1):y=\(b.y+1):w=\(b.w-2):h=\(b.w-2)"}
final class Render {
    let lock=NSLock()
    private var stopped=false
    private var tasks=[Process]()
    var cancelled:Bool {lock.lock();defer{lock.unlock()};return stopped}
    func cancel(){lock.lock();defer{lock.unlock()};stopped=true; for p in tasks where p.isRunning {p.terminate()}}
    func start(_ p:Process)throws{
        lock.lock();defer{lock.unlock()}
        guard !stopped else{throw Issue("Cancelled")}
        try p.run();tasks.append(p)
    }
    func export(_ c:Clip,_ detail:Detail,_ target:URL,_ report:@escaping(Double)->Void)throws{
        guard !FileManager.default.fileExists(atPath:target.path),c.url.standardizedFileURL != target.standardizedFileURL else{throw Issue("Choose a new filename. Existing files are never overwritten.")}
        guard !detail.output.isEmpty else{throw Issue("Check the square before exporting.")}
        if let p=c.photo {
            report(0.25)
            let data=try p.export(detail)
            guard !cancelled else{throw Issue("Cancelled")}
            try data.write(to:target,options:[.withoutOverwriting])
            return
        }
        let b=detail.box,fill=detail.fit.isEmpty
        let temp=target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
        defer{try? FileManager.default.removeItem(at:temp)}
        let enc=Process(),dec=Process(),input=Pipe(),out=Pipe(),progress=Pipe()
        let common=["-v","error","-nostdin","-i",c.url.path]
        var options=common
        if fill {
            options += ["-vf",fillFilter(b),"-map","0:v:0","-progress","pipe:1"]
            enc.standardOutput=progress;enc.standardInput=FileHandle.nullDevice
        }else{
            options += raw(b,c.fps)+["-filter_complex","[0:v:0][1:v:0]overlay=x=\(b.x):y=\(b.y):format=yuv420:eof_action=pass[v]","-map","[v]"]
            enc.standardInput=input;enc.standardOutput=FileHandle.nullDevice
            dec.executableURL=tool
            dec.arguments=common+["-map","0:v:0","-vf",b.crop,"-fps_mode","passthrough","-pix_fmt","yuv420p","-f","rawvideo","pipe:1"]
            dec.standardOutput=out;dec.standardError=FileHandle.nullDevice;dec.standardInput=FileHandle.nullDevice
        }
        options += ["-map","0:a:0?","-c:a",c.copyAudio ? "copy":"aac","-c:v","libx264","-preset","fast","-crf","15","-pix_fmt","yuv420p","-movflags","+faststart","-n",temp.path]
        enc.executableURL=tool;enc.arguments=options;enc.standardError=FileHandle.nullDevice
        defer{for p in [dec,enc] where p.isRunning{p.terminate()}}
        try start(enc)
        if fill {
            while true {
                let data=progress.fileHandleForReading.availableData
                if data.isEmpty{break}
                for line in String(decoding:data,as:UTF8.self).split(separator:"\n") where line.hasPrefix("out_time_us="){
                    if let us=Double(line.dropFirst(12)){report(min(0.99,us/1000000/c.duration))}
                }
            }
        }else{
            try start(dec)
            let size=b.w*b.w*3/2,reader=out.fileHandleForReading,writer=input.fileHandleForWriting
            var n=0
            while !cancelled {
                var d=Data()
                while d.count<size {
                    guard let chunk=try reader.read(upToCount:size-d.count),!chunk.isEmpty else{break}
                    d.append(chunk)
                }
                if d.isEmpty{break}
                guard d.count==size else{throw Issue("Incomplete video frame.")}
                patch(&d,b.w,detail.fit)
                try writer.write(contentsOf:d)
                n+=1
                if n%5==0{report(min(0.98,Double(n)/c.duration/c.rate))}
            }
            try? writer.close()
            dec.waitUntilExit()
            guard n>0,dec.terminationStatus==0 else{throw Issue("Could not finish decoding.")}
        }
        enc.waitUntilExit()
        guard !cancelled,enc.terminationStatus==0 else{throw Issue("Export failed. Check available storage and choose a writable folder.")}
        let test=try Clip(temp)
        guard abs(test.duration-c.duration)<0.3,test.width==c.width,test.height==c.height else{throw Issue("The output did not pass the size and duration checks.")}
        try FileManager.default.moveItem(at:temp,to:target)
    }
}
