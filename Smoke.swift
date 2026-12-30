import Foundation
func testRun()throws {
    let args=CommandLine.arguments
    if args[2]=="--batch" {
        let folder = URL(fileURLWithPath: args[3], isDirectory: true)
        var failures = 0
        let items = args.dropFirst(4).map { BatchItem(url: URL(fileURLWithPath: $0)) }
        BatchWriter.run(items, folder: folder, job: Render(), started: { _ in }, finished: { i, output, problem in
            if output == nil { failures += 1 }
            print(items[i].url.lastPathComponent, output?.lastPathComponent ?? problem ?? "Skipped")
        })
        if failures > 0 { throw Issue("\(failures) images need review.") }
        return
    }
    let c=try Clip(URL(fileURLWithPath:args[2]))
    let t=Double(args[4]) ?? 0
    var b=c.start
    if let k=args.firstIndex(of:"--square"),args.count>k+3,
       let x=Double(args[k+1]),let y=Double(args[k+2]),let w=Double(args[k+3]){
        b=Box.make(x,y,w,c)
    }
    print(c.width,c.height,c.isPhoto ? "photo":"video",b)
    let part=try analyze(c,t,b,1,args.contains("--fill"))
    let f=try frame(c,t)
    print(part.fit, f.count)
    try Render().export(c,part,URL(fileURLWithPath:args[3])){_ in}
}
