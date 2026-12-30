import SwiftUI
import AppKit
import UniformTypeIdentifiers

let mint=Color(red:0.35,green:0.92,blue:0.78)
let night=Color(red:0.060,green:0.069,blue:0.085)
let panel=Color(red:0.096,green:0.108,blue:0.134)
func clock(_ t:Double)->String{String(format:"%02d:%05.2f",Int(t)/60,t.truncatingRemainder(dividingBy:60))}
final class Studio:ObservableObject {
    @Published var items: [BatchItem] = []
    @Published var selected = 0
    @Published var writing: Int?
    @Published var batchMessage = ""
    @Published var notice = ""
    var origin:Box?
    @Published var hover=false
    @Published var compare=false
    @Published var clip:Clip?
    @Published var picture:NSImage?
    @Published var box=Box(x:0,y:0,w:120)
    @Published var time=0.0
    @Published var fill=false
    @Published var strength=1.0
    @Published var loading=false
    @Published var detail:Detail?
    @Published var issue=""
    @Published var saved:URL?
    @Published var render:Render?
    @Published var progress=0.0
    var ticket=0, shot=0, scanToken=0
    var busy:Bool {render != nil || loading}
    var queue=DispatchQueue(label:"studio.frames",qos:.userInitiated)
    weak var host:NSWindow?
    func choose(){
        guard !busy else{return}
        let p=NSOpenPanel()
        p.allowedContentTypes=[.movie,.mpeg4Movie,.quickTimeMovie,.png,.jpeg,.heic,.heif,.webP,.tiff];p.allowsMultipleSelection=true;p.canChooseDirectories=false
        guard let window=host,window.attachedSheet==nil else{return}
        p.beginSheetModal(for:window){[weak self] response in
            if response == .OK{self?.openFiles(p.urls)}
        }
    }
    func open(_ url:URL){
        guard !busy,url.isFileURL else{return}
        loading=true;issue="";saved=nil;ticket+=1;shot+=1;scanToken+=1
        queue.async{
            do{
                let v=try Clip(url)
                let d=try frame(v,0)
                DispatchQueue.main.async{
                    self.items=[];self.selected=0;self.batchMessage="";self.loading=false;self.clip=v;self.picture=NSImage(data:d);self.time=0
                    self.compare=false;self.origin=nil;self.fill=false;self.strength=1;self.box=v.start;self.update()
                }
            }catch{DispatchQueue.main.async{self.loading=false;self.notice=error.localizedDescription;self.scanPending()}}
        }
    }
    func seek(_ t:Double){
        guard let c=clip,!busy else{return}
        time=min(c.duration,max(0,t));shot+=1
        let k=shot,at=time
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12){
            guard self.shot==k else{return}
            self.queue.async{
                do{
                    let d=try frame(c,at)
                    DispatchQueue.main.async{if self.shot==k{self.picture=NSImage(data:d)}}
                } catch {DispatchQueue.main.async{if self.shot==k{self.issue=error.localizedDescription}}}
            }
        }
        update()
    }
    func update(editing:Bool=true){
        guard let c=clip,!busy else{return}
        if inBatch && editing {recordEdit()}
        compare=false;detail=nil;issue="";saved=nil;ticket+=1
        let k=ticket,area=box,t=time,s=strength,mode=fill
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18){
            guard self.ticket==k else{return}
            self.queue.async{
                do{
                    let result=try analyze(c,t,area,s,mode)
                    DispatchQueue.main.async{
                        guard self.ticket==k else{return}
                        self.detail=result
                        if self.inBatch {
                            let i=self.selected
                            self.items[i].ready = !result.output.isEmpty
                            if result.output.isEmpty && self.items[i].destination == nil { self.items[i].problem = "No star detected" }
                            else if self.items[i].problem == "No star detected" { self.items[i].problem=nil }
                        }
                    }
                }catch{DispatchQueue.main.async{if self.ticket==k{self.issue=error.localizedDescription}}}
            }
        }
    }
    func move(_ area:Box){
        guard !busy,area != box else{return}
        box=area;update()
    }
    func export(){
        guard !busy,let c=clip,let d=detail,!d.output.isEmpty else{return}
        let save=NSSavePanel()
        save.nameFieldStringValue=c.url.deletingPathExtension().lastPathComponent+(c.isPhoto ? "-Clean.png":"-Clean.mp4")
        save.allowedContentTypes=c.isPhoto ? [.png]:[.mpeg4Movie];save.canCreateDirectories=true
        save.title="Export a clean copy";save.prompt="Export"
        guard let window=host,window.attachedSheet==nil else{return}
        save.beginSheetModal(for:window){[weak self] response in
            guard response == .OK,let u=save.url else{return}
            self?.beginExport(c,d,u)
        }
    }
    private func beginExport(_ c:Clip,_ d:Detail,_ u:URL){
        guard !busy,clip?.url==c.url else{return}
        let job=Render();render=job;progress=0;issue="";saved=nil
        DispatchQueue.global(qos:.userInitiated).async{
            do{
                try job.export(c,d,u){p in DispatchQueue.main.async{self.progress=p}}
                DispatchQueue.main.async{self.render=nil;self.saved=u}
            }catch{DispatchQueue.main.async{
                self.render=nil;self.issue=job.cancelled ? "Export cancelled." : error.localizedDescription
            }}
        }
    }
}
struct Action:ButtonStyle{
    var primary=false
    func makeBody(configuration:Configuration)->some View{
        configuration.label.font(.system(size:13,weight:.semibold))
        .padding(.horizontal,16).frame(height:37)
        .foregroundStyle(primary ? night:Color.white)
        .background(primary ? mint : Color.white.opacity(0.095),in:RoundedRectangle(cornerRadius:9))
        .opacity(configuration.isPressed ? 0.64:1)
    }
}
struct CanvasView:View{
    @ObservedObject var m:Studio
    let c:Clip
    var body:some View{
        GeometryReader { g in
            let scale=min(g.size.width/Double(c.width),g.size.height/Double(c.height))
            let w=Double(c.width)*scale,h=Double(c.height)*scale
            let b=m.box
            let side=Double(b.w)*scale
            ZStack(alignment:.topLeading){
                if let pic=m.picture{Image(nsImage:pic).resizable().frame(width:w,height:h)}
                if c.isPhoto,m.compare,let patch=m.detail?.output,let region=NSImage(data:patch){
                    Rectangle().frame(width:side,height:side).offset(x:Double(b.x)*scale,y:Double(b.y)*scale)
                        .blendMode(.destinationOut)
                    Image(nsImage:region).resizable().frame(width:side,height:side).offset(x:Double(b.x)*scale,y:Double(b.y)*scale)
                }else{
                ZStack(alignment:.topLeading){
                    Rectangle().stroke(Color.black.opacity(0.6),lineWidth:3)
                    Rectangle().stroke(mint,lineWidth:1.7)
                    ForEach(0..<4){j in
                        RoundedRectangle(cornerRadius:2).fill(mint).frame(width:7,height:7)
                        .position(x:j%2==0 ? 0:side,y:j<2 ? 0:side)
                    }
                }.frame(width:side,height:side).offset(x:Double(b.x)*scale,y:Double(b.y)*scale)
                }
            }
            .frame(width:w,height:h).compositingGroup().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged{v in
                guard !m.compare else{return}
                let b0=m.origin ?? m.box
                m.origin=b0
                let sx=v.startLocation.x/scale-b0.midX,sy=v.startLocation.y/scale-b0.midY
                let half=Double(b0.w)/2
                let x=v.location.x/scale,y=v.location.y/scale
                if abs(abs(sx)-half)<min(9/scale,half*0.45) && abs(abs(sy)-half)<min(9/scale,half*0.45){
                    let fixedX=b0.midX+(sx>0 ? -half:half),fixedY=b0.midY+(sy>0 ? -half:half)
                    let size=min(Double(c.maxBox),max(24,max((x-fixedX)*(sx>0 ? 1 : -1),(y-fixedY)*(sy>0 ? 1 : -1))))
                    m.move(Box.make(fixedX+(sx>0 ? size/2 : -size/2),fixedY+(sy>0 ? size/2 : -size/2),size,c))
                }else{
                    let inside=abs(sx)<=half && abs(sy)<=half
                    m.move(Box.make(x-(inside ? sx:0),y-(inside ? sy:0),Double(b0.w),c))
                }
            }.onEnded{_ in m.origin=nil})
            .position(x:g.size.width/2,y:g.size.height/2)
        }
    }
}
struct Inspector:View{
    @ObservedObject var m:Studio
    let c:Clip
    func tile(_ name:String,_ bytes:Data?)->some View {
        VStack(alignment:.leading,spacing:7){
            ZStack{
                RoundedRectangle(cornerRadius:9).fill(night)
                if let bytes=bytes,let img=NSImage(data:bytes){
                    Image(nsImage:img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:9))
                }else if m.detail==nil && m.issue.isEmpty{
                    ProgressView().controlSize(.small)
                }else{Image(systemName:"viewfinder").foregroundStyle(.secondary)}
            }.frame(width:128,height:128)
            Text(name).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            Group{
                HStack{
                    Text("Selection").font(.system(size:19,weight:.semibold))
                    Spacer()
                    Button("Reset"){m.fill=false;m.strength=1;m.box=c.start;m.update()}.buttonStyle(.plain).foregroundStyle(mint)
                }
                Text("Click the logo to place the square. Drag it to move, or pull a corner to resize.").font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack{Text("Square size");Spacer();Text("\(m.box.w) px").monospacedDigit().foregroundStyle(.secondary)}
                Slider(value:Binding(get:{Double(m.box.w)},set:{m.move(Box.make(m.box.midX,m.box.midY,$0,c))}),in:24...Double(c.maxBox),step:4)
                Divider()
                Picker("Repair",selection:Binding(get:{m.fill},set:{m.fill=$0;m.update()})){
                    Text("Gemini star").tag(false)
                    Text("Fill square").tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                HStack(spacing:12){tile("Original",m.detail?.input);tile("Preview",m.detail?.output)}
                if m.fill{
                    Text("Reconstructs the entire square from its edges. Use a snug box on a plain background.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }else{
                    HStack{Text("Strength");Spacer();Text("\(Int((m.strength*100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)}
                    Slider(value:Binding(get:{m.strength},set:{m.strength=$0;m.update()}),in:0.5...1.5,step:0.05)
                    if let d=m.detail{
                        if d.output.isEmpty{
                            Text(c.isPhoto ? "No star found. Fit the box closer to the tips, or try Fill square." : "No clear star found. Center it with a little space around each tip, or try another frame.").foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                        }else{
                            Label("Star detected · \(Int(d.fit[2])) px",systemImage:"checkmark.circle.fill").foregroundStyle(mint)
                        }
                    }
                }
            }.disabled(m.busy)
            Spacer(minLength:2)
            if !m.issue.isEmpty{Text(m.issue).foregroundStyle(.orange).font(.caption).fixedSize(horizontal:false,vertical:true)}
            if m.inBatch {
                if let problem=m.items[m.selected].problem, problem != "No star detected" {
                    Text(problem).font(.caption).foregroundStyle(.orange).lineLimit(3).help(problem)
                }
                if let url=m.items[m.selected].destination {
                    Button{NSWorkspace.shared.activateFileViewerSelecting([url])} label:{
                        Label("Show saved photo",systemImage:"folder")
                    }.buttonStyle(.plain).foregroundStyle(mint)
                } else {
                    Text("Adjustments apply to this photo only.").font(.caption).foregroundStyle(.secondary)
                }
            } else {
            if let u=m.saved{
                Button{NSWorkspace.shared.activateFileViewerSelecting([u])}label:{Label("Show export in Finder",systemImage:"folder")}.buttonStyle(.plain).foregroundStyle(mint)
            }
            if let job=m.render{
                HStack{Text("Exporting  \(Int(m.progress*100))%").monospacedDigit();Spacer()
                    Button("Cancel"){job.cancel()}}
                ProgressView(value:m.progress)
            }else{
                let ready=m.detail?.output.isEmpty==false && !m.busy
                Button{m.export()}label:{Label(c.isPhoto ? "Export clean PNG":"Export clean MP4",systemImage:"square.and.arrow.up").frame(maxWidth:.infinity)}
                .buttonStyle(Action(primary:true)).disabled(!ready).opacity(ready ? 1:0.4)
                .keyboardShortcut("e",modifiers:.command)
            }
            }
        }.padding(22).frame(width:312).background(panel)
    }
}
struct StudioView:View{
    @ObservedObject var m:Studio
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:12){
                Image(systemName:"viewfinder").font(.system(size:21,weight:.medium)).foregroundStyle(mint)
                Text("Gemini Cleaner").font(.system(size:17,weight:.semibold))
                Text(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "").font(.caption).foregroundStyle(.secondary)
                if let c=m.clip{
                    Divider().frame(height:18)
                    Text(c.url.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
                Spacer()
                Button{m.choose()}label:{Label("Open files",systemImage:"folder")}
                .buttonStyle(Action()).keyboardShortcut("o",modifiers:.command).disabled(m.busy)
            }.padding(.horizontal,22).frame(height:68).background(panel)
            Divider()
            if let c=m.clip{
                HStack(spacing:0){
                    if m.inBatch {
                        BatchSidebar(m:m)
                        Divider()
                    }
                    VStack(spacing:14){
                        CanvasView(m:m,c:c).padding(.top,4)
                        if c.isPhoto{
                            HStack{
                                Text("\(c.width) × \(c.height) px").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                Spacer()
                                Picker("View",selection:$m.compare){
                                    Text("Select").tag(false)
                                    Text("Clean preview").tag(true)
                                }.labelsHidden().pickerStyle(.segmented).frame(width:206)
                                .disabled(m.detail?.output.isEmpty != false)
                                Spacer()
                                if !m.inBatch {Text("Full-size PNG").foregroundStyle(.secondary).font(.caption)}
                            }
                        }else{
                        HStack{
                            Text(clock(m.time))
                            Slider(value:Binding(get:{m.time},set:{m.seek($0)}),in:0...c.duration)
                            Text(clock(c.duration))
                        }.monospacedDigit().font(.caption)
                        HStack{
                            Text("\(c.width) × \(c.height)   ·   \(String(format:"%g",c.rate)) fps")
                            Spacer()
                            Text("Drag the timeline to check a frame")
                        }.foregroundStyle(.secondary).font(.caption)
                        }
                    }.padding(20).disabled(m.busy)
                    Divider()
                    Inspector(m:m,c:c)
                }
            }else{
                VStack(spacing:16){
                    Image(systemName:"photo.on.rectangle.angled").font(.system(size:44,weight:.light)).foregroundStyle(mint)
                    Text("Drop photos or a video here").font(.system(size:29,weight:.semibold))
                    Text("Select multiple photos to clean them together and save them to one folder.").foregroundStyle(.secondary)
                    Button{m.choose()}label:{Text("Choose files…")}.buttonStyle(Action(primary:true)).padding(.top,7)
                    Text("PNG   ·   JPEG   ·   HEIC   ·   WebP   ·   TIFF     /     MP4   ·   MOV   ·   M4V").font(.caption).foregroundStyle(.secondary)
                    if !m.issue.isEmpty{Text(m.issue).foregroundStyle(.orange)}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay(RoundedRectangle(cornerRadius:20).strokeBorder(Color.white.opacity(0.18),style:StrokeStyle(lineWidth:1.5,dash:[6,7]))).padding(30)
                Label("Processed locally on your Mac. Your original stays untouched.",systemImage:"lock").foregroundStyle(.secondary).padding(.bottom,24)
            }
        }.background(night).tint(mint).preferredColorScheme(.dark)
        .frame(minWidth:m.inBatch ? 970:860,minHeight:715)
        .alert("Gemini Cleaner",isPresented:Binding(get:{!m.notice.isEmpty},set:{if !$0{m.notice=""}})){
            Button("OK"){m.notice=""}
        } message:{Text(m.notice)}
        .overlay{if m.loading{ZStack{Color.black.opacity(0.6);ProgressView("Opening file…")}}}
        .overlay{if m.hover{RoundedRectangle(cornerRadius:14).strokeBorder(mint,lineWidth:3)}}
        .onDrop(of:[UTType.fileURL],isTargeted:$m.hover){providers in
            m.acceptDrop(providers)
        }
    }
}
