import Foundation

enum GuardMode: String, CaseIterable, Identifiable {
    // CaseIterable supplies the presentation order for the panel and status menu.
    case daily, smart, travel, selected, continuous
    var id: Self { self }
    var watchesTasks: Bool { self == .selected || self == .smart }
    var title: String {
        switch self {
        case .daily: return "日常模式"
        case .continuous: return "持续运行"
        case .selected: return "指定任务"
        case .smart: return "智能跟随"
        case .travel: return "出行模式"
        }
    }
    var icon: String {
        switch self {
        case .daily: return "desktopcomputer"
        case .continuous: return "bolt.shield.fill"
        case .selected: return "checklist"
        case .smart: return "waveform.path.ecg"
        case .travel: return "bag"
        }
    }
}

enum FinishAction: String, CaseIterable, Identifiable {
    case release, sleep, notify
    var id: Self { self }
    var title: String {
        switch self {
        case .release: return "解除守护"
        case .sleep: return "请求睡眠"
        case .notify: return "仅提醒"
        }
    }
}

enum TurnStatus: String {
    case running, waiting, completed, interrupted, failed, uncertain
    var active: Bool { self == .running || self == .waiting }
    var title: String {
        switch self {
        case .running: return "执行中"
        case .waiting: return "等待中"
        case .completed: return "已完成"
        case .failed: return "失败"
        case .interrupted: return "已中断"
        case .uncertain: return "待确认"
        }
    }
}

struct WatchedTurn: Equatable, Identifiable {
    let id: String                     // Thread ID. Only used in memory.
    let turnID: String                 // Exact run we actually observed.
    let name: String
    let status: TurnStatus
    let updated: Int64

    var canSelect: Bool {
        !id.isEmpty && !turnID.isEmpty && (status.active || status == .completed)
    }
}

struct ActivitySnapshot: Equatable {
    var tasks: [WatchedTurn] = []
    var readable = false
    var jobs: [String] = []
    var runningWork = false
    var processesKnown = false
    var assertions: [String] = []
    var otherAssertion = false
    var assertionsKnown = false
    var idle: TimeInterval?
    var cpu: Int?
    var gpu: Int?
    var memory: Int?
    var sampledAt: TimeInterval = 0

    var active: [WatchedTurn] { tasks.filter { $0.status.active } }
    var selectableIDs: Set<String> { Set(tasks.filter(\.canSelect).map(\.id)) }
    func selection(_ ids: Set<String>) -> [WatchedTurn]? {
        guard readable, !ids.isEmpty, ids.isSubset(of: selectableIDs) else { return nil }
        return tasks.filter { ids.contains($0.id) }
    }
    var hasUnknown: Bool { tasks.contains { $0.status == .uncertain } }
    var canForceSleep: Bool {
        readable && !hasUnknown && active.isEmpty && processesKnown && !runningWork &&
        assertionsKnown && !otherAssertion
    }
}

struct FollowPolicy {
    enum Decision: Equatable {
        case standby, protecting(Int), waiting(String), countdown(Int)
        case release(String), sleep, notify
    }
    // Thread subscriptions survive idle periods. Only an observed live turn
    // can start protection or later provide evidence for finishing a batch.
    private(set) var selectedIDs = Set<String>()
    private var completedBeforeBatch: [String:String] = [:]
    private(set) var watched: [String:String] = [:]
    private var readySince: TimeInterval?
    private var lastUpdate: TimeInterval?
    private var verifying = false

    init(_ tasks: [WatchedTurn] = []) {
        for row in tasks where row.canSelect {
            selectedIDs.insert(row.id)
            if row.status.active { watched[row.id] = row.turnID }
            else { completedBeforeBatch[row.id] = row.turnID }
        }
    }

    mutating func rearmSelection() {
        completedBeforeBatch.merge(watched) { _, latest in latest }
        watched.removeAll()
        lastUpdate = nil
        cancelCountdown()
    }

    mutating func cancelCountdown() { readySince = nil; verifying = false }

    mutating func evaluate(mode: GuardMode, action: FinishAction, delay: TimeInterval,
                           snapshot: ActivitySnapshot, networkOK: Bool, now: TimeInterval) -> Decision {
        guard mode.watchesTasks else { cancelCountdown(); return .standby }
        if let lastUpdate, now < lastUpdate || now - lastUpdate > 40 { cancelCountdown() }
        lastUpdate = now
        guard snapshot.readable, now >= snapshot.sampledAt, now - snapshot.sampledAt <= 12 else {
            cancelCountdown()
            return .waiting("暂时读不到任务状态，暂停收尾")
        }
        let rows = snapshot.tasks
        for row in rows where row.status.active && !row.turnID.isEmpty {
            if mode == .smart || (selectedIDs.contains(row.id) && completedBeforeBatch[row.id] != row.turnID) {
                if watched[row.id] != row.turnID { cancelCountdown() }
                watched[row.id] = row.turnID
            }
        }
        guard !watched.isEmpty else { cancelCountdown(); return .standby }
        var count = 0
        for (thread, exactTurn) in watched {
            guard let row = rows.first(where: { $0.id == thread }), row.turnID == exactTurn else {
                cancelCountdown()
                return .waiting("选中的轮次已变化或不可见，请核对任务")
            }
            switch row.status {
            case .running, .waiting: count += 1
            case .completed: break
            case .interrupted, .failed, .uncertain:
                cancelCountdown()
                return .waiting("有任务\(row.status.title)，请核对后再收尾")
            }
        }
        if count > 0 {
            cancelCountdown()
            return .protecting(count)
        }
        // Never treat an outage, a disappearing process, or a stale snapshot as completion.
        if !networkOK {
            cancelCountdown()
            return .waiting("等待网络恢复并复核任务")
        }
        if !snapshot.processesKnown || snapshot.hasUnknown {
            cancelCountdown()
            return .waiting("后台状态尚未确认，继续守护")
        }
        if snapshot.runningWork {
            cancelCountdown()
            return .waiting("仍有后台计算任务，继续守护")
        }
        if !snapshot.active.isEmpty && action != .notify {
            cancelCountdown()
            return .waiting("其他 Codex 任务仍在运行")
        }
        if action == .sleep && (!snapshot.assertionsKnown || snapshot.idle == nil) {
            cancelCountdown()
            return .waiting("无法确认系统空闲状态，暂不睡眠")
        }
        if readySince == nil { readySince = now }
        let remaining = max(60,delay) - (now - (readySince ?? now))
        if remaining > 0 { return .countdown(Int(ceil(remaining))) }
        // Require one more fresh observation on a later pass, including new work and user input.
        if !verifying { verifying = true; return .countdown(0) }
        cancelCountdown()
        switch action {
        case .notify: return .notify
        case .release: return .release("任务完成，恢复系统休眠策略")
        case .sleep:
            guard snapshot.canForceSleep else { return .release("其他应用仍有防休眠请求，交由系统决定") }
            guard let idle = snapshot.idle, idle >= max(300,delay) else {
                return .release("检测到近期操作，仅解除守护")
            }
            return .sleep
        }
    }
}
