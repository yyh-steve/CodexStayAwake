import AppKit
import IOKit.ps
import Combine
import SwiftUI

private func powerChanged(_ raw: UnsafeMutableRawPointer?) {
    guard let raw else { return }
    let object = Unmanaged<GuardController>.fromOpaque(raw).takeUnretainedValue()
    DispatchQueue.main.async { object.tick() }
}

@MainActor final class GuardController: NSObject, ObservableObject {
    @Published var page: PanelPage = .overview {
        didSet {
            comparingModes = false
            if page != .tasks { taskQuery = "" }
            if panelVisible { requestSample(); if page == .history { loadReport() } }
        }
    }
    @Published var comparingModes = false
    @Published private(set) var mode: GuardMode = .daily
    @Published private(set) var activity = ActivitySnapshot()
    @Published private(set) var followLine = ""
    @Published private(set) var travelOnBattery = false
    @Published private(set) var smartDefault = true
    @Published private(set) var completionAction = FinishAction.release
    @Published private(set) var delayMinutes = 5
    @Published private(set) var recentReport = SessionReport()
    @Published private(set) var followedIDs = Set<String>()
    @Published private(set) var countingDown = false
    @Published var picks = Set<String>()
    @Published var taskQuery = ""
    @Published var draftMode = GuardMode.selected {
        didSet {
            guard draftMode != oldValue else { return }
            taskQuery = ""
            if panelVisible && page == .tasks { requestSample() }
        }
    }
    @Published var requestedRepeat = true
    @Published private(set) var repeatSelection = false
    @Published var requestedAction = FinishAction.release
    @Published var requestedMinutes = 5
    @Published var travelConfirm = false
    private var policy = FollowPolicy()
    @Published private(set) var watts: Int?
    private var trend = AdapterTrend()
    private var lastAdapterRead: TimeInterval?
    private let sampler = ActivitySampler()
    private let indexSignal = IndexSignal()
    private var sampling = false
    private var refreshQueued = false
    private var sampleGeneration = 0
    private var sampleTimer: Timer?
    private var panelVisible = false
    private var previousWait = ""
    private var longReminder = false
    private var latestWake: TimeInterval = 0
    private var closing = false
    @Published private(set) var enabled = false
    @Published private(set) var power = PowerSample.unknown
    @Published private(set) var armed = false
    @Published private(set) var duration = "尚未开启"
    let network = GuardNetwork()
    private var networkUpdates: AnyCancellable?
    @Published private(set) var notice = ""
    @Published private(set) var recent = "准备就绪"
    @Published private(set) var logFailure = false
    var onChange: (() -> Void)?
    var onWarning: ((String) -> Void)?
    var onDisabled: (() -> Void)?
    let log: EventLog
    private let lease = AwakeLease()
    private var timer: Timer?
    private var powerSource: CFRunLoopSource?
    private var userActivity: NSObjectProtocol?
    private var started: Date?
    private var powerPolicy = PowerPolicy()
    private var heartbeat: TimeInterval = 0
    private var restartAttempts: [TimeInterval] = []
    private var prefs: UserDefaults?
    private var sleepNoticeAt: TimeInterval?
    private let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    #if GUARD_TEST
    private var testTime: TimeInterval?
    var testPID: Int32? { lease.pid }
    func prepareHarness() {
        testTime = 1000
        network.prepareHarness()
    }
    func inject(_ snapshot: ActivitySnapshot) {
        testTime = snapshot.sampledAt
        activity = snapshot
        consume(snapshot)
    }
    private var now: TimeInterval { testTime ?? ProcessInfo.processInfo.systemUptime }
    #else
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    #endif
    var needsAttention: Bool { !notice.isEmpty || network.needsAttention || power.heat >= 2 || logFailure || (enabled && !armed) }
    var cooling: Bool { power.heat >= 2 }
    var summary: String {
        guard enabled else { return mode.watchesTasks ? "等待任务" : "已关闭" }
        guard armed else { return "等待保护" }
        return power.plugged == true ? "插电保护中" : "防空闲休眠"
    }
    var networkLabel: String { network.networkLabel }

    func resetNetworkCountdown() {
        policy.cancelCountdown()
        countingDown = false
    }

    init(log: EventLog = EventLog()) {
        self.log = log
        super.init()
        network.controller = self
        networkUpdates = network.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    func initialize(enable: Bool, follow: Bool = false, sleepAfter: Bool = false,
                    startInactive: Bool = false) {
        let defaults = UserDefaults.standard
        prefs = defaults
        network.configure(defaults)
        travelOnBattery = defaults.bool(forKey:"TravelOnBattery")
        smartDefault = defaults.object(forKey:"SmartOnOpen") as? Bool ?? true
        power = MacPower.sample()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(powerChanged, context)?.takeRetainedValue() {
            powerSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        let wc = NSWorkspace.shared.notificationCenter
        wc.addObserver(self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(thermalChange),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        record("应用已启动 · \(power.source) \(power.level)")
        // A one-time relaunch after an update must respect an explicitly disabled switch.
        // Do not change the user's SmartOnOpen preference.
        if startInactive { onChange?() }
        else if follow || (!enable && smartDefault) {
            requestedAction = sleepAfter ? .sleep : .release
            choose(.smart)
        } else if enable { start() } else { onChange?() }
    }

    func refreshView() {
        if enabled { tick() } else { power = MacPower.sample(); onChange?() }
    }

    func start() { choose(.continuous) }
    func startDefault() {
        if smartDefault {
            requestedAction = .release
            requestedMinutes = 5
            choose(.smart)
        } else { start() }
    }
    func setSmartDefault(_ value:Bool) {
        smartDefault = value
        prefs?.set(value,forKey:"SmartOnOpen")
        record(value ? "下次打开自动跟随，完成后仅解除守护" : "下次打开使用日常模式")
    }

    private func startProtection() {
        guard !enabled, !network.busy else { return }
        power = MacPower.sample()
        if let refusal = PowerPolicy.refuseStart(power) { warn(refusal); return }
        do { try lease.start() } catch { warn("防休眠进程无法启动，请检查系统 caffeinate。"); return }
        started = Date()
        longReminder = false
        trend = AdapterTrend()
        lastAdapterRead = nil
        armed = lease.running
        enabled = true
        indexSignal.stop()
        notice = ""
        powerPolicy = PowerPolicy()
        restartAttempts = []
        sleepNoticeAt = nil
        heartbeat = now
        userActivity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .automaticTerminationDisabled],
            reason: "监测长任务的供电、温度和网络")
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        t.tolerance = 1
        timer = t
        RunLoop.main.add(t, forMode: .common)
        record("守护开启 · \(power.source) \(power.level) · \(power.lid) · caffeinate -is · 助手 PID \(lease.pid ?? 0)")
        network.start()
        tick()
        if power.heat == 2 && notice.isEmpty { warn("系统温度较高，请保持通风，必要时开盖降温。") }
    }

    func stop(reason: String = "已手动关闭") {
        resetFollow(to:.daily)
        releaseProtection(reason:reason)
        onChange?()
    }

    private func releaseProtection(reason: String) {
        guard enabled else { return }
        enabled = false
        armed = false
        timer?.invalidate()
        timer = nil
        network.stop()
        lease.stop()
        if let token = userActivity { ProcessInfo.processInfo.endActivity(token) }
        userActivity = nil
        duration = "按系统设置休眠"
        started = nil
        notice = ""
        record("\(reason) · 已释放本应用的防休眠请求")
        onDisabled?()
        onChange?()
    }

    func shutdown() {
        closing = true
        indexSignal.stop()
        sampleTimer?.invalidate()
        sampleTimer = nil
        stop(reason: "应用退出")
        network.stop()
        if let source = powerSource { CFRunLoopSourceInvalidate(source); powerSource = nil }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        record("应用已退出")
    }

    func tick() {
        let before = power
        let sample = MacPower.sample()
        if before != sample { power = sample }
        guard enabled else { return }
        if before.plugged != sample.plugged || sample.lidClosed != before.lidClosed {
            record("\(sample.source) \(sample.level) · \(sample.lid)")
        }
        if before.heat != sample.heat { record("系统热状态 · \(sample.thermalText)") }
        let stamp = now
        readAdapter(sample)
        switch powerPolicy.inspect(sample, now: stamp) {
        case .sleep:
            // Never repeat after wake. The user must explicitly re-arm the next session.
            guard MacPower.sample().low else { powerPolicy = PowerPolicy(); return }
            stop(reason: "电量 \(sample.level)，低于 30%")
            record("低电量保护 · 正在复核供电并请求睡眠")
            let message = MacPower.sleepIfStillOnLowBattery()
            if message == "已请求系统睡眠" {
                notice = "已触发低电量保护，请接电后重新开启。"
                record(message)
                onChange?()
            } else { warn(message) }
            return
        case .releaseHeat:
            stop(reason: "系统热状态危急")
            warn("系统温度过高，已释放防休眠。请保持通风，降温后再开启。")
            return
        case .releaseInvalid:
            stop(reason: "持续无法确定供电状态")
            warn("无法读取供电状态，已停止守护。请检查电源。")
            return
        case .warn:
            warn("电量剩余 \(sample.level)。低于 30% 时会请求睡眠，请及时接电。")
        case .none:
            if before.heat != sample.heat && sample.heat == 2 {
                warn("系统温度较高，请保持通风，必要时开盖降温。")
            } else if before.plugged == true && sample.onBattery {
                warn("电源已断开。电池供电时合盖可能睡眠，建议打开盖子。")
            }
        }
        if let lost = trend.note(sample,now:stamp) {
            record("插电时电量下降 \(lost) 个百分点 · 当前 \(sample.level)")
            if notice.isEmpty {
                warn("插电时电量仍下降了 \(lost) 个百分点，请检查充电器功率和线缆。")
            }
        }
        if travelOnBattery && sample.onBattery && sample.lidClosed == true && sample.usable {
            // Recheck on the last boundary. Unplugging while open never triggers this.
            let confirm = MacPower.sample()
            if confirm.onBattery && confirm.lidClosed == true && confirm.usable {
                enterTravel()
                record("已合盖且使用电池，触发出行保护")
                handleSleepResult(MacPower.requestSleep(.closedOnBattery))
                return
            }
        }
        if sample.plugged != true && notice.hasPrefix("插电时电量") { clearNotice() }
        if sample.plugged == true && (notice.hasPrefix("电源已断开") || notice.hasPrefix("电量剩余")) { clearNotice() }
        if sample.heat < 2 && notice.hasPrefix("系统温度较高") { clearNotice() }
        if !lease.running {
            armed = false
            restartAttempts = restartAttempts.filter { stamp - $0 < 120 }
            guard restartAttempts.count < 3 else {
                stop(reason: "防休眠助手反复退出")
                warn("无法维持防休眠，已停止守护。请检查日志。")
                return
            }
            restartAttempts.append(stamp)
            do { try lease.start(); armed = lease.running; record("已重新启动防休眠助手") }
            catch { record("防休眠助手重启失败") }
        }
        if let started {
            let secs = max(0, Int(Date().timeIntervalSince(started)))
            if secs >= 43200 && !longReminder {
                longReminder = true
                warn("守护已持续 12 小时，请确认仍需运行并保持通风。")
            }
            let label = secs < 60 ? "刚刚开启" : secs < 3600 ? "已运行 \(secs / 60) 分钟" : "已运行 \(secs / 3600) 小时 \((secs / 60) % 60) 分钟"
            if duration != label { duration = label }
        }
        if stamp - heartbeat >= 900 {
            heartbeat = stamp
            record("定时检查 · \(power.source) \(power.level) · \(power.lid) · 热状态\(power.thermalText) · \(networkLabel)", show: false)
        }
        // A lid-close may enter DarkWake without a matching full wake. A running timer
        // is evidence the process can work, so don't wait indefinitely for an AppKit event.
        if let last = sleepNoticeAt, stamp - last >= 12 {
            sleepNoticeAt = nil
            network.resume()
            record("系统允许后台执行，恢复网络检测")
        }
        if sleepNoticeAt == nil { network.tick() }
        onChange?()
    }

    @objc private func thermalChange() {
        Task { @MainActor [weak self] in self?.tick() }
    }
    @objc private func sleeping() {
        guard enabled else { return }
        sleepNoticeAt = now
        resetNetworkCountdown()
        network.pause()
        record("系统通知即将睡眠 · \(MacPower.sample().lid)")
    }
    @objc private func waking() {
        latestWake = now
        resetNetworkCountdown()
        sampleGeneration += 1
        requestSample()
        guard enabled else { return }
        sleepNoticeAt = nil
        network.resume()
        record("系统已唤醒，准备复查连接")
        tick()
    }

    var activeMode: Bool { enabled || mode.watchesTasks }
    var listedTasks: [WatchedTurn] {
        let query = taskQuery.trimmingCharacters(in:.whitespacesAndNewlines)
        guard draftMode == .selected else { return activity.tasks }
        let rows = query.isEmpty ? activity.tasks : activity.tasks.filter { $0.name.localizedCaseInsensitiveContains(query) }
        // Keep applied subscriptions visible. Checking a box while editing
        // must not move that row under the pointer at the next refresh.
        return rows.sorted { a,b in
            let pinnedA = mode == .selected && followedIDs.contains(a.id)
            let pinnedB = mode == .selected && followedIDs.contains(b.id)
            if pinnedA != pinnedB { return pinnedA }
            if a.status.active != b.status.active { return a.status.active }
            if a.updated != b.updated { return a.updated > b.updated }
            return a.id < b.id
        }
    }
    var canApplyDraft: Bool {
        draftMode == .smart ? activity.readable : activity.selection(picks) != nil
    }
    var unavailablePicks: Set<String> {
        activity.readable ? picks.subtracting(activity.selectableIDs) : []
    }
    func awaitingNewTurn(_ id: String) -> Bool {
        mode == .selected && followedIDs.contains(id) && policy.watched[id] == nil
    }
    private var standbyLine: String {
        mode == .selected ? "指定任务 · 已选 \(followedIDs.count) 个对话，等待新任务" : "等待 Codex 开始任务"
    }
    var followDescription: String {
        if !followLine.isEmpty { return followLine }
        return mode == .travel ? "已停止守护，准备出行" : duration
    }
    func setTravelOnBattery(_ value: Bool) {
        travelOnBattery = value
        prefs?.set(value, forKey:"TravelOnBattery")
        record("合盖断电出行保护已" + (value ? "开启" : "关闭"))
        onChange?()
    }
    private func readAdapter(_ state: PowerSample) {
        guard state.plugged == true else { watts = nil; lastAdapterRead = nil; return }
        if lastAdapterRead.map({now - $0 < 60}) == true { return }
        lastAdapterRead = now
        let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String:Any]
        watts = (adapter?["Watts"] as? Int).flatMap { (1...300).contains($0) ? $0 : nil }
    }

    func showPanel(_ visible: Bool) {
        panelVisible = visible
        if !visible {
            comparingModes = false
            travelConfirm = false
            taskQuery = ""
            activity = ActivitySnapshot()
        }
        resetSampleTimer()
        if visible {
            refreshView()
            readAdapter(power)
            requestSample()
            if activity.cpu == nil {
                DispatchQueue.main.asyncAfter(deadline:.now()+0.8) { [weak self] in
                    if self?.panelVisible == true { self?.requestSample() }
                }
            }
            if page == .history { loadReport() }
        }
    }

    private func resetSampleTimer() {
        sampleTimer?.invalidate()
        sampleTimer = nil
        guard !closing, panelVisible || mode.watchesTasks else { return }
        let seconds: TimeInterval = panelVisible ? 4 : 10
        let t = Timer(timeInterval:seconds,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.requestSample() }
        }
        t.tolerance = panelVisible ? 0.5 : 1
        sampleTimer = t
        RunLoop.main.add(t,forMode:.common)
    }

    func requestSample() {
        #if GUARD_TEST
        if testTime != nil { return }
        #endif
        guard !closing, panelVisible || mode.watchesTasks else { return }
        if sampling { refreshQueued = true; return }
        sampling = true
        let current = sampleGeneration
        let own = lease.pid
        let includeHistory = panelVisible && page == .tasks && draftMode == .selected
        let ids = includeHistory ? followedIDs.union(picks) : followedIDs
        let metrics = panelVisible
        let watch = mode.watchesTasks || panelVisible
        let standby = !enabled && mode.watchesTasks && policy.watched.isEmpty
        if standby {
            indexSignal.start { [weak self] in self?.requestSample() }
        }
        let sampler = self.sampler
        Task(priority:.utility) { [weak self] in
            let snapshot = await sampler.sample(keeping: ids, leasePID: own, watch:watch, metrics:metrics,
                                                standby:standby, includeHistory:includeHistory)
            guard let self, !self.closing else { return }
            self.sampling = false
            if current == self.sampleGeneration {
                if !self.enabled && self.panelVisible {
                    let value = MacPower.sample()
                    if value != self.power { self.power = value }
                    self.readAdapter(value)
                }
                if self.panelVisible { self.activity = snapshot }
                self.consume(snapshot)
            }
            if self.refreshQueued {
                self.refreshQueued = false
                self.requestSample()
            }
        }
    }

    private func resetFollow(to newMode: GuardMode, policy nextPolicy: FollowPolicy = FollowPolicy()) {
        sampleGeneration += 1
        indexSignal.stop()
        mode = newMode
        policy = nextPolicy
        followedIDs = nextPolicy.selectedIDs
        if newMode != .selected { repeatSelection = false }
        countingDown = false
        followLine = ""
        previousWait = ""
        travelConfirm = false
        resetSampleTimer()
    }

    // Browsing the comparison and editing a task draft never change the active policy.
    func selectModeFromOverview(_ target: GuardMode) {
        comparingModes = false
        if target.watchesTasks {
            draftMode = target
            page = .tasks
        } else if target != mode {
            choose(target)
        }
    }

    @discardableResult func choose(_ target: GuardMode) -> Bool {
        if target == .daily { stop(); return true }
        if target == .travel { enterTravel(); return true }
        guard !network.busy else { warn("网络状态正在更新，请稍后再切换模式。"); return false }
        var nextPolicy = FollowPolicy()
        if target == .selected {
            guard let chosen = activity.selection(picks),
                  now >= activity.sampledAt, now - activity.sampledAt < 12 else {
                warn("无法确认所选对话，请刷新后再应用。")
                requestSample()
                return false
            }
            nextPolicy = FollowPolicy(chosen)
        }
        let state = MacPower.sample()
        if let message = PowerPolicy.refuseStart(state) { warn(message); return false }
        resetFollow(to:target, policy:nextPolicy)
        notice = ""
        record("运行模式 · \(target.title)")
        if target == .continuous {
            startProtection()
            if !enabled && mode == .continuous { resetFollow(to:.daily) }
        } else {
            draftMode = target
            completionAction = requestedAction
            delayMinutes = [1,5,10,15,30].contains(requestedMinutes) ? requestedMinutes : 5
            record("任务收尾 · \(delayMinutes) 分钟后\(completionAction.title)")
            followLine = "正在核对运行状态"
            if target == .selected {
                repeatSelection = completionAction == .release && requestedRepeat
                record("指定任务 · 已选 \(followedIDs.count) 个对话 · \(repeatSelection ? "解除后继续跟随" : "仅本轮")")
                if policy.watched.isEmpty {
                    releaseProtection(reason:"所选对话暂无新任务")
                    followLine = standbyLine
                } else {
                    startProtection()
                    if !enabled {
                        if mode == .selected { resetFollow(to:.daily) }
                        return false
                    }
                }
            }
            requestSample()
        }
        onChange?()
        return mode == target
    }

    func enterTravel() {
        resetFollow(to:.travel)
        releaseProtection(reason:"已进入出行模式")
        notice = ""
        record("出行模式 · 已停止跟随，不会自动恢复")
        requestSample()
        onChange?()
    }

    func confirmTravelSleep() {
        guard mode == .travel, travelConfirm, !enabled else { return }
        travelConfirm = false
        record("出行模式 · 用户确认请求系统睡眠")
        handleSleepResult(MacPower.requestSleep(.manual))
    }

    private func handleSleepResult(_ message: String) {
        if message == "已请求系统睡眠" { record(message) }
        else { warn(message) }
    }

    private func consume(_ snapshot: ActivitySnapshot) {
        guard mode.watchesTasks else { return }
        let isReady = sleepNoticeAt == nil && network.ready
        let previous = policy.watched.count
        let decision = policy.evaluate(mode:mode,action:completionAction,delay:TimeInterval(delayMinutes*60),
                                       snapshot:snapshot,networkOK:isReady,now:now)
        if mode == .smart {
            let ids = Set(policy.watched.keys)
            if ids != followedIDs { followedIDs = ids }
        }
        if previous != policy.watched.count { record("当前跟随 \(policy.watched.count) 个对话") }
        let hadCountdown = countingDown
        if case .countdown = decision { countingDown = true } else { countingDown = false }
        if hadCountdown, case .protecting = decision { record("发现新任务，已取消倒计时") }
        if case .waiting = decision {
            // Keep the warning until the next trusted observation.
        } else if !previousWait.isEmpty {
            if notice == previousWait { clearNotice() }
            previousWait = ""
        }
        switch decision {
        case .standby:
            if enabled {
                releaseProtection(reason:"没有执行中的对话")
                requestSample()
            }
            followLine = standbyLine
        case .protecting(let count):
            if !enabled {
                startProtection()
                if !enabled {
                    if mode.watchesTasks { resetFollow(to:.daily) }
                    onChange?()
                    return
                }
            }
            followLine = "\(mode.title) · 正在守护 \(count) 个任务"
        case .waiting(let reason):
            followLine = reason
            if reason != previousWait {
                previousWait = reason
                if reason.contains("核对") || reason.contains("读不到") {
                    warn(reason)
                } else { record(reason) }
            }
        case .countdown(let seconds):
            guard enabled else { policy.cancelCountdown(); return }
            if !hadCountdown {
                record("已确认所选任务完成 · 开始 \(delayMinutes) 分钟倒计时")
                onWarning?("所选任务已完成，\(delayMinutes) 分钟后\(completionAction.title)。可在菜单栏取消。")
            }
            followLine = seconds == 0 ? "正在复核任务和系统状态" :
                String(format:"%02d:%02d 后%@", seconds/60, seconds%60,completionAction.title)
        case .notify:
            record("已执行收尾 · 仅提醒")
            resetFollow(to:.continuous)
            warn("任务已完成。按「仅提醒」设置，继续保持运行。")
        case .release(let reason):
            finishWatching(reason)
        case .sleep:
            // This is reachable only after an explicit sleep choice, an observed run and
            // two independent finish samples. Never sleep on a timer or an idle process alone.
            guard enabled, snapshot.canForceSleep, isReady, sleepNoticeAt == nil, now - latestWake > 30,
                  now - snapshot.sampledAt < 4,
                  let idle = ActivitySampler.idleSeconds(), idle >= Double(max(5,delayMinutes)*60) else {
                finishWatching("末次检查状态有变化，已取消主动睡眠")
                return
            }
            let other = ActivitySampler.assertions(own:lease.pid)
            guard other.known, !other.other else {
                finishWatching("其他应用可能需要继续运行，仅解除守护")
                return
            }
            let wait = Double(max(5,delayMinutes)*60)
            finishWatching("任务已完成，复查通过，准备请求睡眠")
            handleSleepResult(MacPower.requestSleep(.idleAfterTask(wait)))
        }
        onChange?()
    }

    private func finishWatching(_ reason: String) {
        record("已执行收尾 · " + reason)
        if mode == .selected && repeatSelection && completionAction == .release {
            // Keep the applied subscriptions, never the unconfirmed edits in picks.
            var next = policy
            next.rearmSelection()
            resetFollow(to:.selected, policy:next)
        } else {
            resetFollow(to:mode == .smart ? .smart : .daily)
        }
        releaseProtection(reason:reason)
        if mode.watchesTasks {
            followLine = standbyLine
            requestSample()
        }
        onWarning?(reason)
        onChange?()
    }

    func loadReport() {
        let url = log.file
        Task { [weak self] in
            let value = await Task.detached(priority:.utility) { SessionReport.read(url) }.value
            self?.recentReport = value
        }
    }

    func record(_ line: String, show: Bool = true) {
        logFailure = !log.write(line)
        if show { recent = "\(clock.string(from: Date()))  \(line)" }
    }
    func warn(_ text: String) {
        notice = text
        record(text)
        onWarning?(text)
        onChange?()
    }
    func clearNotice() {
        notice = ""
        onChange?()
    }
    func openLog() {
        if !FileManager.default.fileExists(atPath: log.file.path) { record("查看运行日志") }
        if let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([log.file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
        } else { NSWorkspace.shared.activateFileViewerSelecting([log.file]) }
    }

    #if GUARD_TEST
    func warnForPreview(_ message: String) { notice = message }
    func preview(_ state: String) {
        enabled = state != "off" && state != "travel"
        mode = state == "travel" ? .travel : (enabled ? .continuous : .daily)
        activity = .example
        watts = state == "low" ? nil : 70
        if state.hasPrefix("tasks") || state == "grace" {
            mode = .selected
            followLine = state == "grace" ? "2 分 15 秒后请求睡眠" : "指定任务 · 正在守护 2 个任务"
            completionAction = .sleep
            requestedAction = .sleep
            picks = Set(activity.active.map(\.id))
            followedIDs = picks
            policy = FollowPolicy(activity.active)
            countingDown = state == "grace"
        }
        if state.hasPrefix("standby") || state == "mixed" {
            mode = .selected
            enabled = state == "mixed"
            if !enabled {
                activity.tasks.removeAll { $0.status.active }
                activity.jobs = ["Codex"]
                activity.runningWork = false
                activity.assertions = []
            }
            picks = enabled ? ["a","c"] : ["c"]
            followedIDs = picks
            policy = FollowPolicy(activity.selection(picks)!)
            repeatSelection = true
            followLine = enabled ? "指定任务 · 正在守护 1 个任务" : standbyLine
        }
        if state == "history" { recentReport = .example }
        if state.hasPrefix("smart") {
            mode = .smart
            draftMode = .smart
            followedIDs = Set(activity.active.map(\.id))
            followLine = "智能跟随 · 正在守护 2 个任务"
        }
        armed = enabled
        duration = enabled ? "已运行 3 小时 18 分钟" : "按系统设置休眠"
        power = PowerSample(plugged: state != "low", percent: state == "low" ? 34 : 100, lidClosed: false, heat: 0)
        network.preview(state)
        if state == "tasks-finished" {
            mode = .daily
            enabled = false
            armed = false
            picks = []
            followedIDs = []
            activity.tasks.removeAll { $0.status.active }
            requestedAction = .release
        }
        if state == "low" { notice = "电量剩余 34%。低于 30% 时会请求睡眠，请及时接电。" }
    }
    #endif
}
