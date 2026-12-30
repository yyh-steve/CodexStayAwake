import Foundation

struct PowerSample: Equatable {
    let plugged: Bool?
    let percent: Int?
    let lidClosed: Bool?
    let heat: Int

    var onBattery: Bool { plugged == false }
    var usable: Bool { plugged == true || (onBattery && percent.map { (0...100).contains($0) } == true) }
    var low: Bool { onBattery && percent.map { (0..<30).contains($0) } == true }
    var warning: Bool { onBattery && percent.map { (0...35).contains($0) } == true }
    var source: String {
        switch plugged {
        case true?: return "接通电源"
        case false?: return "使用电池"
        default: return "电源未知"
        }
    }
    var level: String { percent.map { "\($0)%" } ?? "未知" }
    var thermalText: String {
        switch heat {
        case 0: return "正常"
        case 1: return "温热"
        case 2: return "较高"
        case 3...: return "危急"
        default: return "未知"
        }
    }
    var lid: String { lidClosed.map { $0 ? "已合盖" : "已开盖" } ?? "盖子状态未知" }
    static let unknown = PowerSample(plugged: nil, percent: nil, lidClosed: nil, heat: -1)
}

/// No action in this file calls macOS or mutates a system setting.
struct PowerPolicy {
    enum Action: Equatable { case none, warn, sleep, releaseHeat, releaseInvalid }
    private var notified = false
    private var invalidSince: TimeInterval?
    private var cutoffHandled = false

    static func refuseStart(_ sample: PowerSample) -> String? {
        if !sample.usable { return "无法确认供电状态，稍后再试。" }
        if sample.low { return "电量低于 30%，请先接通电源。" }
        if sample.heat >= 3 { return "系统温度过高，请先让 Mac 降温。" }
        return nil
    }

    mutating func inspect(_ sample: PowerSample, now: TimeInterval) -> Action {
        if sample.low {
            guard !cutoffHandled else { return .none }
            cutoffHandled = true
            return .sleep
        }
        if sample.heat >= 3 { return .releaseHeat }
        if !sample.usable {
            if invalidSince == nil { invalidSince = now }
            return now - (invalidSince ?? now) >= 30 ? .releaseInvalid : .none
        }
        invalidSince = nil
        if sample.plugged == true || (sample.percent ?? 0) > 37 {
            notified = false
            cutoffHandled = false
        }
        if sample.warning && !notified {
            notified = true
            return .warn
        }
        return .none
    }
}

/// An adapter can remain connected while a heavy workload draws on the battery.
/// Treat a sustained loss as a warning, never as permission to force sleep on AC.
struct AdapterTrend {
    private var points: [(time:TimeInterval,charge:Int)] = []
    private var reported = false

    mutating func note(_ sample: PowerSample, now: TimeInterval) -> Int? {
        guard sample.plugged == true, let level = sample.percent, (0...100).contains(level) else {
            points.removeAll(keepingCapacity:true)
            reported = false
            return nil
        }
        points.removeAll { now < $0.time || now - $0.time > 1800 }
        if let previous = points.last, now - previous.time < 50 { return nil }
        points.append((now,level))
        guard let peak = points.first(where: { now - $0.time >= 300 && $0.charge - level >= 3 }),
              let latest = points.dropLast().last, latest.charge >= level else {
            if let low = points.map(\.charge).min(), level >= low + 2 { reported = false }
            return nil
        }
        guard !reported else { return nil }
        reported = true
        return peak.charge - level
    }
}
