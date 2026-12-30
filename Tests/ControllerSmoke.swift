import Foundation
import AppKit
import IOKit.pwr_mgt

// The guard being tested has a separate temporary log and never initializes live
// network settings or the real sleep function. Only our own short lease is real.
@main struct ControllerSmoke {
    static func assertLease(_ pid:Int32,_ active:Bool) {
        var raw:Unmanaged<CFDictionary>?
        precondition(IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess)
        let rows = raw?.takeRetainedValue() as? [NSNumber:[[String:Any]]]
        let types = (rows?[NSNumber(value:pid)] ?? []).compactMap{ $0["AssertType"] as? String }
        if active {
            precondition(types.contains("PreventSystemSleep") && types.contains("PreventUserIdleSystemSleep"))
            precondition(!types.contains("PreventUserIdleDisplaySleep"))
        } else { precondition(types.isEmpty) }
    }
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Guard-Control-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let model = GuardController(log:EventLog(directory:dir))
        model.prepareHarness()
        defer { model.shutdown() }
        func task(_ name:String, _ state:TurnStatus, _ turn:String? = nil) -> WatchedTurn {
            WatchedTurn(id:name,turnID:turn ?? ("turn-"+name),name:"private-label-"+name,status:state,updated:0)
        }
        func pass(_ t: Double, _ rows:[WatchedTurn], busy:Bool = false) {
            model.inject(ActivitySnapshot(tasks: rows, readable:true, runningWork:busy, processesKnown:true, assertionsKnown:true,
                                          idle:9000, sampledAt:t))
        }
        var warnings = [String]()
        model.onWarning = { warnings.append($0) }
        precondition(Set(GuardMode.allCases.map(\.summary)).count == GuardMode.allCases.count)
        for draft in [GuardMode.selected, .smart] {
            model.comparingModes = true
            model.selectModeFromOverview(draft)
            precondition(!model.comparingModes && model.page == .tasks && model.draftMode == draft)
            precondition(model.mode == .daily && !model.enabled && model.testPID == nil)
            model.page = .overview
        }
        model.comparingModes = true
        model.showPanel(false)
        precondition(!model.comparingModes && model.mode == .daily)
        model.startDefault()
        pass(1000,[])
        precondition(!model.enabled && model.mode == .smart && model.completionAction == .release && model.delayMinutes == 5)
        let live = task("a",.running), done = task("a",.completed)
        pass(1010,[live])
        guard let pid = model.testPID else { fatalError("no helper") }
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(pid,true)
        model.comparingModes = true
        model.selectModeFromOverview(.selected)
        precondition(model.mode == .smart && model.draftMode == .selected && model.testPID == pid)
        model.page = .overview
        precondition(!model.comparingModes)
        pass(1020,[done],busy:true)
        precondition(model.enabled && !model.countingDown)
        pass(1030,[done])
        precondition(model.countingDown)
        pass(1040,[done,task("b",.running)])
        precondition(!model.countingDown && model.enabled && model.testPID == pid)
        for t in stride(from:1050.0,through:1350.0,by:10.0) {
            pass(t,[done,task("b",.completed)])
            precondition(model.enabled && model.countingDown && model.testPID == pid)
        }
        pass(1360,[done,task("b",.completed)])
        precondition(!model.enabled && model.mode == .smart && !model.countingDown)
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(pid,false)
        pass(1370,[task("c",.running)])
        guard let next = model.testPID else { fatalError("could not resume") }
        precondition(pid != next && model.mode == .smart && model.enabled)
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(next,true)
        pass(1380,[task("c",.failed)])
        precondition(model.enabled && !model.countingDown)
        model.enterTravel()
        precondition(!model.enabled && model.mode == .travel)
        pass(1390,[live])
        precondition(!model.enabled && model.testPID == nil)
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(next,false)
        model.confirmTravelSleep()
        model.selectModeFromOverview(.daily)
        precondition(model.mode == .daily && !model.activeMode)
        let other = task("b",.running)
        let past = task("a",.completed,"original")
        let idle = task("c",.completed,"prior")
        pass(1400,[past,other,idle])
        model.selectModeFromOverview(.selected)
        precondition(!model.canApplyDraft)
        model.picks = [past.id,idle.id]
        precondition(model.canApplyDraft && model.unavailablePicks.isEmpty)
        model.taskQuery = "LABEL-A"
        precondition(model.listedTasks == [past] && model.canApplyDraft)
        model.taskQuery = "nothing"
        precondition(model.listedTasks.isEmpty && model.picks.count == 2 && model.canApplyDraft)
        model.taskQuery = ""
        model.choose(.selected)
        precondition(model.mode == .selected && model.activeMode && model.repeatSelection)
        precondition(model.summary == "等待任务" && !model.enabled && model.testPID == nil)
        precondition(model.awaitingNewTurn("a") && model.awaitingNewTurn("c"))
        let applied: Set<String> = ["a","c"]
        model.showPanel(false)
        for t in stride(from:1410.0,through:1800.0,by:10.0) {
            pass(t,[past,other,idle])
            precondition(model.testPID == nil && model.followedIDs == applied && !model.countingDown)
        }
        pass(1810,[live,idle,other])
        guard let armed = model.testPID else { fatalError("preselected task didn't start") }
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(armed,true)
        precondition(model.mode == .selected && model.enabled && model.followedIDs == applied)
        precondition(!model.awaitingNewTurn("a") && model.awaitingNewTurn("c"))
        pass(1820,[done,other,idle])
        precondition(model.followedIDs == applied && !model.countingDown && model.enabled)
        pass(1830,[done,idle])
        precondition(model.countingDown)
        let resumed = task("c",.waiting,"resumed"), resolved = task("c",.completed,"resumed")
        pass(1840,[done,resumed])
        precondition(!model.countingDown && model.testPID == armed && !model.awaitingNewTurn("c"))
        model.picks = ["b"]
        model.requestedRepeat = false
        for t in stride(from:1850.0,through:2160.0,by:10.0) { pass(t,[done,resolved]) }
        precondition(model.mode == .selected && !model.enabled && model.testPID == nil && !model.countingDown)
        precondition(model.repeatSelection && model.followedIDs == applied && model.picks == ["b"])
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(armed,false)
        pass(2170,[done,resolved,other])
        precondition(!model.enabled && model.awaitingNewTurn("c"))
        let again = task("a",.running,"again")
        pass(2180,[again,resolved,other])
        guard let renewed = model.testPID else { fatalError("repeating selected mode didn't restart") }
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(renewed,true)
        precondition(renewed != armed && model.followedIDs == applied && !model.awaitingNewTurn("a"))
        model.picks = ["missing", "c"]
        precondition(!model.canApplyDraft && model.unavailablePicks == ["missing"])
        model.choose(.selected)
        precondition(model.followedIDs == applied && model.testPID == renewed)
        model.picks = ["c"]
        model.choose(.selected)
        precondition(model.mode == .selected && !model.repeatSelection && !model.enabled && !model.countingDown)
        try await Task.sleep(nanoseconds:350_000_000)
        assertLease(renewed,false)
        pass(2190,[again,resolved])
        precondition(model.testPID == nil && model.followedIDs == ["c"])
        pass(2200,[task("c",.running,"once")])
        precondition(model.enabled)
        for t in stride(from:2210.0,through:2520.0,by:10.0) { pass(t,[task("c",.completed,"once")]) }
        precondition(model.mode == .daily && !model.enabled && model.followedIDs.isEmpty)
        pass(2530,[task("c",.running,"later")])
        precondition(model.mode == .daily && !model.enabled)
        model.requestedRepeat = true
        for action in [FinishAction.notify,.sleep] {
            model.requestedAction = action
            pass(2540,[idle])
            model.choose(.selected)
            precondition(model.activeMode && !model.repeatSelection && !model.enabled)
            for t in stride(from:2550.0,through:2900.0,by:10.0) { pass(t,[idle]) }
            precondition(model.mode == .selected && !model.enabled && !model.countingDown)
            model.stop()
            pass(2910,[resumed])
            precondition(model.mode == .daily && !model.enabled)
        }
        print("PASS Completed selection, scoped search, standby, fresh turns, mixed work, drafts, repeat, one-shot, manual stop and actual lease handover.")
        let log = try String(contentsOf:model.log.file,encoding:.utf8)
        precondition(log.contains("已执行收尾") && log.contains("已取消倒计时") && !log.contains("private-label") && !log.contains("请求系统睡眠"))
        precondition(!warnings.isEmpty)
        print("PASS AppKit smart idle → protect → wait for compute → cancel on new turn → 5 virtual minutes → release → reacquire → travel. Real assertions verified. No sleep or external network.")
    }
}
