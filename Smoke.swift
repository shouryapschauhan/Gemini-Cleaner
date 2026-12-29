import Foundation
func testRun()throws {
  let c=try Clip(URL(fileURLWithPath:CommandLine.arguments[2]))
  let t=Double(CommandLine.arguments[4]) ?? 0
  let b=c.start
  print(c.width,c.height,c.duration,c.rate,c.fps,b)
  let part=try analyze(c,t,b,1,CommandLine.arguments.contains("--fill"))
  let f=try frame(c,t)
  print(part.fit, f.count)
  try Render().export(c,part,URL(fileURLWithPath:CommandLine.arguments[3])){_ in}
}
