import Foundation

enum PanelPage: String,CaseIterable,Identifiable {
    case overview = "概览", tasks = "任务", history = "记录", settings = "设置"
    var id: Self { self }
}

struct SessionReport: Equatable {
    struct Entry: Identifiable,Equatable {
        let id:Int
        let time:String
        let text:String
    }
    var events: [Entry] = []
    var outages = 0
    var recoveries = 0
    var sleeps = 0
    var finishes = 0

    static func read(_ url:URL) -> Self {
        var lines: [String] = []
        for name in ["守护日志.2.log","守护日志.1.log",url.lastPathComponent] {
            let source = url.deletingLastPathComponent().appendingPathComponent(name)
            var info = stat()
            guard lstat(source.path,&info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
                  info.st_uid == getuid(), info.st_size <= 1_100_000,
                  let text = try? String(contentsOf:source,encoding:.utf8) else { continue }
            lines.append(contentsOf:text.split(separator:"\n").suffix(2000).map(String.init))
        }
        return parse(lines)
    }

    static func parse(_ lines:[String], now:Date = Date()) -> Self {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        let clock = DateFormatter()
        clock.locale = fmt.locale
        clock.dateFormat = "HH:mm:ss"
        var report = SessionReport()
        var offline = false
        for line in lines.suffix(3000) {
            guard line.count > 27, let date = fmt.date(from:String(line.prefix(25))),
                  (0...86400).contains(now.timeIntervalSince(date)) else { continue }
            let event = String(line.dropFirst(27))
            if event.contains("连续失败 1 次") || event == "网络路径不可用" {
                if !offline { report.outages += 1 }
                offline = true
            }
            if event.hasPrefix("连接已恢复") { report.recoveries += 1; offline = false }
            if event.hasPrefix("应用已启动") { offline = false }
            if event.hasPrefix("系统通知即将睡眠") { report.sleeps += 1 }
            if event.hasPrefix("已执行收尾") { report.finishes += 1 }
            if event.hasPrefix("定时检查") { continue }
            report.events.append(Entry(id:report.events.count,time:clock.string(from:date),text:event))
        }
        report.events = Array(report.events.suffix(80).reversed())
        return report
    }
    #if GUARD_TEST
    static let example = SessionReport(events: [
        Entry(id:0,time:"08:13:53",text:"任务完成，恢复系统休眠策略"),
        Entry(id:1,time:"08:08:43",text:"已确认所选任务完成 · 开始 5 分钟倒计时"),
        Entry(id:2,time:"04:35:12",text:"连接已恢复 · Wi-Fi"),
        Entry(id:3,time:"04:34:25",text:"网络路径不可用"),
        Entry(id:4,time:"00:35:36",text:"接通电源 100% · 已合盖"),
        Entry(id:5,time:"00:14:16",text:"运行模式 · 智能跟随")
    ],outages:1,recoveries:1,sleeps:0,finishes:1)
    #endif
}

#if GUARD_TEST
extension ActivitySnapshot {
    static let example = ActivitySnapshot(tasks: [
        WatchedTurn(id:"a",turnID:"A",name:"Blender 飞行动画制作",status:.running,updated:10),
        WatchedTurn(id:"b",turnID:"B",name:"文档整理与转录",status:.running,updated:9),
        WatchedTurn(id:"c",turnID:"C",name:"月度报表分析",status:.completed,updated:7),
        WatchedTurn(id:"d",turnID:"D",name:"原型验证",status:.completed,updated:6)
    ],readable:true,jobs:["Blender","Codex ×2","Python ×3"],runningWork:true,processesKnown:true,
        assertions:["视频会议","长任务守护","caffeinate（Python）"],otherAssertion:true,assertionsKnown:true,
        idle:40,cpu:32,gpu:68,memory:71,sampledAt:ProcessInfo.processInfo.systemUptime)
}
#endif
