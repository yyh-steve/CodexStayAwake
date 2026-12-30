import Foundation

@main struct PolicyTests {
    static var count = 0
    static func test(_ okay: @autoclosure () -> Bool, _ label: String, line: Int = #line) {
        guard okay() else { fatalError("Failed line \(line): \(label)") }
        count += 1
    }
    static func sample(_ percent: Int?, _ ac: Bool? = false, _ heat: Int = 0) -> PowerSample {
        PowerSample(plugged: ac, percent: percent, lidClosed: true, heat: heat)
    }

    static func battery() {
        for n in 0...100 {
            var p = PowerPolicy()
            test(p.inspect(sample(n,true), now:0) == .none,"AC guard at \(n)%")
            test(PowerPolicy.refuseStart(sample(n,true)) == nil,"start AC at \(n)%")
            test(p.inspect(sample(n),now:5) == (n < 30 ? .sleep : n <= 35 ? .warn : .none),"battery boundary \(n)%")
            test((PowerPolicy.refuseStart(sample(n)) != nil) == (n < 30),"start battery at \(n)%")
        }
        var p = PowerPolicy()
        test(p.inspect(sample(36),now:0) == .none,"no early warning")
        test(p.inspect(sample(35),now:2) == .warn,"warning at 35")
        test(p.inspect(sample(34),now:4) == .none,"no repeated warning")
        test(p.inspect(sample(30),now:12) == .none,"30 is allowed")
        test(p.inspect(sample(29),now:16) == .sleep,"below 30")
        test(p.inspect(sample(29),now:18) == .none,"one request only")
        test(p.inspect(sample(29,true),now:26) == .none,"replug")
        test(p.inspect(sample(32),now:30) == .warn,"battery warning resets after AC")
        test(p.inspect(sample(32,true,2),now:36) == .none,"serious state monitored")
        test(p.inspect(sample(32,true,3),now:39) == .releaseHeat,"critical temperature")
        test(PowerPolicy.refuseStart(sample(100,true,3)) != nil,"critical startup refused")
        test(PowerPolicy.refuseStart(sample(nil)) != nil,"missing battery percent")
        test(PowerPolicy.refuseStart(sample(37,nil)) != nil,"unknown provider")
        test(p.inspect(sample(nil),now:48) == .none,"brief gap")
        test(p.inspect(sample(nil),now:77) == .none,"29s grace")
        test(p.inspect(sample(nil),now:78) == .releaseInvalid,"cannot measure")
        test(p.inspect(sample(100,true),now:79) == .none,"plugged recovered")
        test(p.inspect(sample(nil),now:80) == .none,"new grace")
        test(MacPower.sleepIfStillOnLowBattery().contains("测试模式"),"no hardware sleep in unit tests")
    }

    static func journal() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("TaskGuard-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:dir) }
        let logger=EventLog(directory:dir,fileLimit:100)
        for n in 0..<15 { test(logger.write("记录 \(n) 供电正常"),"log entry") }
        let entries=try FileManager.default.contentsOfDirectory(atPath:dir.path)
        test(entries.count == 3,"bounded rotation")
        let attrs=try FileManager.default.attributesOfItem(atPath:logger.file.path)
        test((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600,"private logs")
        let data=try String(contentsOf:logger.file,encoding:.utf8)
        test(data.contains("记录 14"),"latest event retained")
    }

    static func main() throws {
        battery()
        try journal()
        print("PASS \(count) checks. No system sleep or settings change.")
    }
}
