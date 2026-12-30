import Foundation
import SQLite3

@main struct FollowTests {
    typealias Decision = FollowPolicy.Decision
    static var total = 0
    static func expect(_ value:@autoclosure () -> Bool,_ reason:String,line:Int = #line) {
        guard value() else { fatalError("Follow test failed at \(line): \(reason)") }
        total += 1
    }
    static func row(_ id:String = "a", _ run:String = "1", _ status:TurnStatus = .running) -> WatchedTurn {
        WatchedTurn(id:id,turnID:run,name:"Test",status:status,updated:0)
    }
    static func snap(_ rows:[WatchedTurn], _ t:Double) -> ActivitySnapshot {
        ActivitySnapshot(tasks:rows,readable:true,processesKnown:true,assertionsKnown:true,idle:3600,sampledAt:t)
    }
    static func read(_ p:inout FollowPolicy,_ s:ActivitySnapshot,_ now:Double,mode:GuardMode = .smart,
                     action:FinishAction = .release,network:Bool = true) -> Decision {
        p.evaluate(mode:mode,action:action,delay:300,snapshot:s,networkOK:network,now:now)
    }
    static func isWaiting(_ decision:Decision) -> Bool { if case .waiting = decision { return true }; return false }

    static func workflow() {
        expect(GuardMode.allCases == [.daily, .smart, .travel, .selected, .continuous], "mode display order")
        let a = row(), b = row("b","2"), aDone = row("a","1",.completed), bDone = row("b","2",.completed)
        for kind in [GuardMode.continuous,.daily,.travel] {
            var p = FollowPolicy()
            expect(read(&p,snap([a,b],0),0,mode:kind) == .standby,"inactive mode cannot arm sleep")
        }
        var p = FollowPolicy()
        expect(read(&p,snap([aDone,bDone],0),0) == .standby,"old completed tasks don't trigger sleep")
        expect(read(&p,snap([a],10),10) == .protecting(1),"starts following")
        expect(read(&p,snap([a,b],20),20) == .protecting(2),"multi-task")
        expect(read(&p,snap([aDone,b],30),30) == .protecting(1),"not done yet")
        expect(read(&p,snap([aDone,bDone],40),40) == .countdown(300),"all done")
        expect(read(&p,snap([aDone,bDone],50),50) == .countdown(290),"countdown advances")
        expect(read(&p,snap([aDone,row("b","3")],60),60) == .protecting(1),"new turn cancels countdown")
        expect(isWaiting(read(&p,snap([aDone,bDone],70),70)),"stale completion rejected")
        for state in [TurnStatus.failed,.uncertain,.interrupted] {
            var policy = FollowPolicy([a])
            expect(isWaiting(read(&policy,snap([row("a","1",state)],0),0)),"failure is not success")
        }
        var q = FollowPolicy([a])
        expect(isWaiting(read(&q,snap([],1),1)),"task disappears")
        expect(isWaiting(read(&q,ActivitySnapshot(),2)),"status DB unavailable")
        expect(isWaiting(read(&q,snap([aDone],0),13)),"stale snapshot")
        expect(isWaiting(read(&q,snap([aDone],14),14,network:false)),"network failure")
        expect(isWaiting(read(&q,snap([aDone,b],15),15,mode:.selected)),"other tasks")
        expect(read(&q,snap([row("a","1",.waiting)],16),16) == .protecting(1),"waiting for input")
        var s = snap([aDone],17)
        s.runningWork = true
        expect(isWaiting(read(&q,s,17)),"external compute")
        s.runningWork = false
        s.processesKnown = false
        expect(isWaiting(read(&q,s,17)),"process inventory failed")
        s.processesKnown = true
        s.assertionsKnown = false
        expect(isWaiting(read(&q,s,17,action:.sleep)),"unknown assertions")
        s.assertionsKnown = true
        s.idle = nil
        expect(isWaiting(read(&q,s,17,action:.sleep)),"unknown user presence")
        expect(read(&q,snap([aDone],20),20) == .countdown(300),"guard resets after uncertainty")
        expect(read(&q,snap([aDone],320),320) == .countdown(300),"no catch-up after stale sample")
        expect(read(&q,snap([aDone],330),330,network:false) != .sleep,"interrupt countdown")
        expect(read(&q,snap([aDone],340),340) == .countdown(300),"fresh delay on reconnect")
        for choice in [FinishAction.release,.sleep,.notify] {
            for fixture in 0...3 {
                var r = FollowPolicy([a])
                var decision: Decision = .standby
                for tick in stride(from:0.0,through:300.0,by:10.0) {
                    decision = read(&r,snap([aDone],tick),tick,action:choice)
                    expect(decision == .countdown(Int(300-tick)),"wait full delay")
                }
                var sample = snap([aDone],310)
                if fixture == 1 { sample.idle = 299 }
                if fixture == 2 { sample.otherAssertion = true }
                if fixture == 3 { sample.tasks = [aDone,b] }
                decision = read(&r,sample,310,action:choice)
                if fixture == 3 { expect(decision == .protecting(1),"new task on last pass");continue }
                if choice == .sleep && fixture == 0 { expect(decision == .sleep,"only safe explicit sleep") }
                else if choice == .notify { expect(decision == .notify,"only alert") }
                else if case .release = decision { expect(true,"release only") }
                else { fatalError("Unexpected completion \(decision)") }
            }
        }
    }
    static func selectedConversations() {
        let past = row("a","past",.completed), older = row("b","previous",.completed)
        let other = row("unselected","1")
        let live = row("a","new"), done = row("a","new",.completed)
        let startB = row("b","new",.waiting), endB = row("b","new",.completed)
        let rows = snap([past,older,other],0)
        expect(rows.selection(["a","b"]) == [past,older],"all finished conversations can be selected")
        expect(rows.selection([]) == nil && rows.selection(["missing","a"]) == nil,"must resolve the full selection")
        expect(ActivitySnapshot(tasks:[past]).selection(["a"]) == nil,"unreadable tasks not selectable")
        for status in [TurnStatus.uncertain, .interrupted, .failed] {
            expect(!row("a","1",status).canSelect,"invalid lifecycle can't be newly applied")
        }
        expect(!row("a","",.completed).canSelect,"completion needs a real turn ID")
        expect(startB.canSelect && live.canSelect,"confirmed active and waiting rows remain selectable")
        for action in FinishAction.allCases {
            var policy = FollowPolicy([past,older])
            expect(policy.selectedIDs == ["a","b"] && policy.watched.isEmpty,"chosen IDs separate from observed runs")
            for t in stride(from:0.0,through:400.0,by:10.0) {
                expect(read(&policy,snap([past,older,other],t),t,mode:.selected,action:action) == .standby,
                       "history and unrelated activity can never start protection or execute a finish action")
            }
            expect(read(&policy,snap([row("a","past"),older],410),410,mode:.selected,action:action) == .standby,
                   "a regressed historical status is not a new turn")
            expect(read(&policy,snap([row("a","missed",.completed),older],420),420,mode:.selected,action:action) == .standby,
                   "a run never seen active cannot finish the batch")
            expect(read(&policy,snap([live,older,other],430),430,mode:.selected,action:action) == .protecting(1),
                   "new live run on an enrolled conversation starts protection")
            expect(policy.watched == ["a":"new"],"unselected conversation and idle subscription excluded")
            expect(isWaiting(read(&policy,snap([past,older],440),440,mode:.selected,action:action)),
                   "old completion cannot finish a live turn")
            expect(isWaiting(read(&policy,snap([older],450),450,mode:.selected,action:action)),
                   "missing live turn cannot finish")
            expect(read(&policy,snap([done,older],460),460,mode:.selected,action:action) == .countdown(300),
                   "idle subscription does not block a real finish")
            expect(read(&policy,snap([done,startB],470),470,mode:.selected,action:action) == .protecting(1),
                   "another preselected thread can wake up during the countdown")
            expect(read(&policy,snap([done,endB],480),480,mode:.selected,action:action) == .countdown(300),
                   "a new full delay is required")
        }
        var mixed = FollowPolicy([live,older])
        expect(read(&mixed,snap([live,older],0),0,mode:.selected) == .protecting(1),"mixed selection arms immediately")
        expect(isWaiting(read(&mixed,snap([done,older,other],10),10,mode:.selected)),"other jobs still block automatic release")
        for t in stride(from:20.0,through:320.0,by:10.0) {
            expect(read(&mixed,snap([done,older],t),t,mode:.selected) == .countdown(Int(320-t)),"confirmed batch can finish")
        }
        if case .release = read(&mixed,snap([done,older],330),330,mode:.selected) {} else { fatalError("did not release") }
        mixed.rearmSelection()
        expect(mixed.watched.isEmpty && mixed.selectedIDs == ["a","b"],"applied scope survives release")
        expect(read(&mixed,snap([live,older],340),340,mode:.selected) == .standby,"retired turn cannot rearm itself")
        expect(read(&mixed,snap([done,startB],350),350,mode:.selected) == .protecting(1),"an idle thread can start a later batch")
        expect(read(&mixed,snap([row("a","another"),startB],360),360,mode:.selected) == .protecting(2),
               "previously completed thread can start again too")
    }

    static func power() {
        func input(_ ac:Bool?,_ n:Int?,closed:Bool? = true) -> PowerSample {
            PowerSample(plugged:ac,percent:n,lidClosed:closed,heat:0)
        }
        let trip = MacPower.SleepReason.closedOnBattery, low = MacPower.SleepReason.lowBattery
        for c in [true,false,nil] as [Bool?] {
            for ac in [true,false,nil] as [Bool?] {
                expect(trip.permits(input(ac,80,closed:c),idle:nil) == (c == true && ac == false),"both lid and battery must be known")
            }
        }
        for value in [-1,0,29,30,31,35,101,nil] as [Int?] {
            expect(!low.permits(input(true,value),idle:500),"never sleep on AC")
            expect(!low.permits(input(nil,value),idle:500),"unknown power")
            expect(low.permits(input(false,value),idle:0) == ((0..<30).contains(value ?? 101)),"cutoff")
        }
        for s in [MacPower.SleepReason.manual,.lowBattery,.closedOnBattery,.idleAfterTask(300)] {
            expect(MacPower.requestSleep(s).contains("测试模式"),"never invoke sleep in test builds")
        }
        let idle = MacPower.SleepReason.idleAfterTask(60)
        expect(!idle.permits(input(true,89),idle:299.999),"at least five minutes idle")
        expect(idle.permits(input(true,89),idle:300),"idle boundary")
        var trend = AdapterTrend()
        expect(trend.note(input(true,86),now:0) == nil,"begins")
        expect(trend.note(input(true,83),now:280) == nil,"no early drain alert")
        expect(trend.note(input(true,82),now:350) == 4,"sustained AC drain")
        expect(trend.note(input(true,82),now:420) == nil,"no repeat")
        expect(trend.note(input(false,82),now:421) == nil,"detach resets")
        expect(trend.note(input(true,76),now:480) == nil,"restarts trend")
    }

    static func lifecycle() {
        let reader = TurnReader()
        func data(_ name:String,_ suffix:String = "") -> Data {
            Data(("{\"timestamp\":\"2026-12-30T06:06:06.115Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\""+name+"\",\"turn_id\":\"unit\""+suffix+"}}\n").utf8)
        }
        let start = data("task_started",",\"started_at\":100")
        let end = data("task_complete",",\"started_at\":100,\"completed_at\":200")
        expect(reader.mark(in:start,thread:"a")?.state == .running,"start")
        expect(reader.mark(in:data("task_complete"),thread:"a")?.state == .uncertain,"incomplete marker")
        expect(reader.mark(in:start+end,thread:"a")?.state == .completed,"completed marker")
        expect(reader.mark(in:start+end.dropLast(),thread:"a") == nil,"partial write")
        expect(reader.mark(in:start+data("turn_aborted"),thread:"a")?.state == .interrupted,"abort")
        expect(reader.mark(in:start+data("error"),thread:"a")?.state == .failed,"error")
        expect(reader.mark(in:start+data("request_user_input"),thread:"a")?.state == .waiting,"input")
        expect(reader.mark(in:data("item_completed",",\"thread_id\":\"other\""),thread:"a") == nil,"wrong thread")
        let prior = TurnMark(turn:"old",state:.completed,when:100,start:1)
        let newer = TurnMark(turn:"new",state:.running,when:120,start:0)
        expect(TurnReader.reconcile(history:prior,file:newer,modified:120,updated:120) == newer,"fresh tail overrides stale index")
        expect(TurnReader.reconcile(history:prior,file:nil,modified:130,updated:120)?.state == .uncertain,"modified but unconfirmed file")
        let ok = TurnMark(turn:"new",state:.completed,when:130,start:110)
        expect(TurnReader.reconcile(history:newer,file:ok,modified:130,updated:130) == ok,"fresh terminal event")
        expect(TurnReader.reconcile(history:ok,file:prior,modified:100,updated:130) == ok,"database newer than truncated file")
    }
    static func fixture() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Guard-Codex-tests-"+UUID().uuidString)
        let sessions = folder.appendingPathComponent("sessions")
        try fm.createDirectory(at:sessions,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:folder) }
        let id = UUID().uuidString
        let file = sessions.appendingPathComponent("rollout-"+id+".jsonl")
        let reader = TurnReader(root:folder)
        expect((try? reader.read()) == nil,"no databases, no invented task statuses")
        func seed(_ dbName:String,_ sql:String) {
            var h: OpaquePointer?
            precondition(sqlite3_open(folder.appendingPathComponent(dbName).path,&h) == 0)
            defer { sqlite3_close(h) }
            precondition(sqlite3_exec(h,sql,nil,nil,nil) == 0)
        }
        let epoch = Int64(Date().timeIntervalSince1970)
        seed("state_5.sqlite","""
        CREATE TABLE threads(id,rollout_path,name,updated_at,updated_at_ms,archived,thread_source);
        INSERT INTO threads VALUES('\(id)','\(file.path)','Test',\(epoch),\(epoch*1000),0,'user');
        INSERT INTO threads VALUES('\(UUID().uuidString)','','Ignored',\(epoch),\(epoch*1000),0,'guardian_review');
        """)
        seed("thread_history_1.sqlite","""
        CREATE TABLE thread_turns(thread_id,turn_id,status,started_at,completed_at,error_json,final_agent_item_id,rollout_ordinal);
        INSERT INTO thread_turns VALUES('\(id)','prior','completed',120,130,NULL,'agent',2);
        """)
        func event(_ type:String,_ timestamp:Int64) -> Data {
            let msg = "{\"timestamp\":\"2026-12-30T06:06:06.115Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(type)\",\"turn_id\":\"new\",\"started_at\":\(epoch-50),\"completed_at\":\(timestamp)}}\n"
            return Data(msg.utf8)
        }
        let initial = event("task_started",0)
        try initial.write(to:file)
        let first = try reader.read()
        expect(first.count == 1 && first.first?.status == .running && first.first?.turnID == "new","real fixture supersedes index")
        try (initial+event("task_complete",epoch)).write(to:file)
        let second = try reader.read()
        expect(second.first?.status == .completed && second.first?.turnID == "new","cache sees completion")
        let cached = try reader.read()
        expect(cached == second,"unchanged reread")
        let oldID = UUID().uuidString
        for index in 1...12 {
            let another = index == 12 ? oldID : UUID().uuidString
            let past = epoch - Int64(172800 * index)
            seed("state_5.sqlite","INSERT INTO threads VALUES('\(another)','','Old \(index)',\(past),\(past*1000),0,'user');")
            seed("thread_history_1.sqlite","INSERT INTO thread_turns VALUES('\(another)','then','completed',10,20,NULL,'agent',1);")
        }
        let recent = try reader.read()
        let all = try reader.read(includeHistory:true)
        let kept = try reader.read(keeping:[oldID])
        expect(!recent.contains { $0.id == oldID },"background sampling stays bounded")
        expect(all.contains { $0.id == oldID && $0.canSelect && $0.name == "Old 12" },"picker includes older completed chats")
        expect(kept.contains { $0.id == oldID && $0.status == .completed },"pinned target visible outside the picker")
        var follow = FollowPolicy(kept.filter { $0.id == oldID })
        expect(read(&follow,snap(kept,1),1,mode:.selected) == .standby,"actual stored history stays dormant")
        seed("state_5.sqlite","UPDATE threads SET updated_at=\(epoch),updated_at_ms=\(epoch*1000) WHERE id='\(oldID)';")
        seed("thread_history_1.sqlite","INSERT INTO thread_turns VALUES('\(oldID)','fresh','inProgress',\(epoch),NULL,NULL,NULL,2);")
        let started = try reader.read(keeping:[oldID])
        expect(read(&follow,snap(started,2),2,mode:.selected) == .protecting(1),"a new indexed turn activates the selected history")
        seed("thread_history_1.sqlite","UPDATE thread_turns SET status='completed',completed_at=\(epoch+1),final_agent_item_id='ok' WHERE thread_id='\(oldID)' AND turn_id='fresh';")
        let finished = try reader.read(keeping:[oldID])
        expect(read(&follow,snap(finished,3),3,mode:.selected) == .countdown(300),"confirmed new completion starts the delay")
    }
    static func report() {
        let lines = ["2026-12-28 10:00:00 +0800  系统通知即将睡眠",
                     "2026-12-30 10:00:00 +0800  网络路径不可用",
                     "2026-12-30 10:01:00 +0800  网络路径不可用",
                     "2026-12-30 10:02:00 +0800  连接已恢复 · Wi-Fi",
                     "2026-12-30 10:03:00 +0800  系统通知即将睡眠 · 已合盖",
                     "2026-12-30 10:04:00 +0800  已执行收尾 · 解除守护"]
        let r = SessionReport.parse(lines,now:Date(timeIntervalSince1970:1798611000))
        expect(r.events.count == 5 && r.sleeps == 1,"24h window")
        expect(r.outages == 1 && r.recoveries == 1 && r.finishes == 1,"distinct outages")
    }
    static func main() throws {
        workflow(); selectedConversations(); power(); lifecycle(); try fixture(); report()
        print("PASS \(total) workflow, task, power and report checks. Sleep stubbed out.")
    }
}
