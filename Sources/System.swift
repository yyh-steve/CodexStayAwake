import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import Darwin

enum MacPower {
    static func sample() -> PowerSample {
        let heat = ProcessInfo.processInfo.thermalState.rawValue
        let lid = lidState()
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return PowerSample(plugged: nil, percent: nil, lidClosed: lid, heat: heat)
        }
        let provider = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        var plugged: Bool?
        switch provider {
        case "AC Power": plugged = true
        case "Battery Power", "UPS Power": plugged = false
        default: break
        }
        var percent: Int?
        if let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [Any] {
            for source in sources {
                guard let data = IOPSGetPowerSourceDescription(info, source as CFTypeRef)?.takeUnretainedValue() as? [String: Any],
                      (data["Type"] as? String) == "InternalBattery" || (data["Transport Type"] as? String) == "Internal" else { continue }
                if let cap = data["Current Capacity"] as? Int, let maxCap = data["Max Capacity"] as? Int,
                   maxCap > 0, cap >= 0, cap <= maxCap {
                    percent = Int((100.0 * Double(cap) / Double(maxCap)).rounded(.down))
                }
                if plugged == nil, let sourceState = data["Power Source State"] as? String {
                    if sourceState == "AC Power" { plugged = true }
                    if sourceState == "Battery Power" { plugged = false }
                }
                break
            }
        }
        return PowerSample(plugged: plugged, percent: percent, lidClosed: lid, heat: heat)
    }

    private static func lidState() -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }

    enum SleepReason {
        case lowBattery, closedOnBattery, idleAfterTask(TimeInterval), manual

        func permits(_ state: PowerSample, idle: TimeInterval?) -> Bool {
            switch self {
            case .lowBattery: return state.low
            case .closedOnBattery: return state.onBattery && state.lidClosed == true && state.usable
            case .idleAfterTask(let duration):
                return state.usable && (idle ?? -1) >= max(300,duration)
            case .manual: return true
            }
        }
    }

    static func sleepIfStillOnLowBattery() -> String { requestSleep(.lowBattery) }

    static func requestSleep(_ reason: SleepReason) -> String {
        #if GUARD_TEST
        return "测试模式，未向系统发送休眠请求"
        #else
        func valid() -> Bool {
            var idle: TimeInterval?
            if case .idleAfterTask = reason { idle = ActivitySampler.idleSeconds() }
            return reason.permits(sample(),idle:idle)
        }
        guard valid() else { return "系统状态已变化，取消休眠请求" }
        let manager = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard manager != IO_OBJECT_NULL else { return "无法连接电源管理服务，请手动休眠" }
        defer { IOServiceClose(manager) }
        guard valid() else { return "系统状态已变化，取消休眠请求" }
        let status = IOPMSleepSystem(manager)
        return status == kIOReturnSuccess ? "已请求系统睡眠" : "系统未接受睡眠请求（\(status)），请手动休眠"
        #endif
    }

}

/// The helper holds -i and -s only for this process. The kernel drops both on helper exit.
/// With -w, even a force-quit of the app cannot leave a permanent assertion.
final class AwakeLease {
    private var child: Process?
    var running: Bool { child?.isRunning == true }
    var pid: Int32? { running ? child?.processIdentifier : nil }

    func start() throws {
        guard !running else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        p.arguments = ["-is", "-w", String(getpid())]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        child = p
    }

    func stop() {
        let previous = child
        child = nil
        if let p = previous, p.isRunning { p.terminate() }
    }
    deinit { stop() }
}

final class EventLog {
    private let directory: URL
    private let fileLimit: Int
    let file: URL
    private let stamp: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return fmt
    }()
    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/长任务守护", isDirectory: true), fileLimit: Int = 1024 * 1024) {
        self.directory = directory
        self.fileLimit = fileLimit
        file = directory.appendingPathComponent("守护日志.log")
    }
    @discardableResult
    func write(_ text: String) -> Bool {
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // URL caches resourceValues within a run loop. Read actual bytes before rotating.
            var attrs = stat()
            if lstat(file.path, &attrs) == 0 && attrs.st_size >= Int64(fileLimit) {
                let one = directory.appendingPathComponent("守护日志.1.log")
                let two = directory.appendingPathComponent("守护日志.2.log")
                if fm.fileExists(atPath: two.path) { try fm.removeItem(at: two) }
                if fm.fileExists(atPath: one.path) { try fm.moveItem(at: one, to: two) }
                try fm.moveItem(at: file, to: one)
            }
            let line = "\(stamp.string(from: Date()))  \(text.replacingOccurrences(of: "\n", with: " "))\n"
            let fd = Darwin.open(file.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { return false }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try handle.write(contentsOf: Data(line.utf8))
            try handle.close()
            return true
        } catch { return false }
    }
}
