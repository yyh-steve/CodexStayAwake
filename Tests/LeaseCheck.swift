import Foundation
@main struct LeaseCheck {
 static func main() throws {
    let g=AwakeLease();try g.start();Thread.sleep(forTimeInterval:0.5)
    guard let pid=g.pid else { print("missing helper");exit(1) }
    func assertions()->String{
      let p=Process(),pipe=Pipe()
      p.executableURL=URL(fileURLWithPath:"/usr/bin/pmset")
      p.arguments=["-g","assertions"];p.standardOutput=pipe
      try! p.run();let data=pipe.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      return String(decoding:data,as:UTF8.self).split(separator:"\n").filter{$0.contains("pid \(pid)(caffeinate)")}.joined(separator:"\n")
    }
    let s=assertions()
    print(s);precondition(s.contains("PreventUserIdleSystemSleep") && s.contains("PreventSystemSleep") && !s.contains("DisplaySleep"))
    g.stop();Thread.sleep(forTimeInterval:0.45);print("Own assertions released",assertions().isEmpty);precondition(assertions().isEmpty)
 }
}
