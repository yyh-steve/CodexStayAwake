import Foundation
import Darwin
import IOKit
import IOKit.pwr_mgt

// The sampler never sends signals to jobs. It only reads process names, parents and CPU time.
actor ActivitySampler {
    private let reader = TurnReader()
    private var lastTicks: (idle:UInt64,total:UInt64)?
    private var lastUse = [Int32:(born:UInt64,total:UInt64)]()
    private var previousSample: TimeInterval?
    private var lastBusy: TimeInterval?
    private static let workers: Set<String> = ["blender","ffmpeg","handbrakecli","xcodebuild","ollama_llama_server","llama-server","whisper-cli","whisper"]
    private struct Job {
        let pid: Int32, parent: Int32
        let name: String
        var compute: Bool
    }

    // The actor serializes CPU deltas and file-cache updates away from AppKit.
    func sample(keeping: Set<String>, leasePID: Int32?, watch: Bool, metrics: Bool, standby: Bool = false,
                includeHistory: Bool = false) -> ActivitySnapshot {
        var output = ActivitySnapshot()
        let time = ProcessInfo.processInfo.systemUptime
        output.sampledAt = time
        if watch, let tasks = try? reader.read(keeping:keeping, includeHistory:includeHistory) {
            output.tasks = tasks
            output.readable = true
        }
        if standby && !metrics { return output }
        output.idle = Self.idleSeconds()
        let list = processes(at:time)
        output.jobs = list.names
        output.processesKnown = list.known
        output.runningWork = list.busy
        let assertions = Self.assertions(own:leasePID, parents:list.parents)
        output.assertions = assertions.names
        output.otherAssertion = assertions.other
        output.assertionsKnown = assertions.known
        if metrics {
            output.cpu = cpuPercent()
            output.gpu = Self.gpuPercent()
            output.memory = Self.memoryPercent()
        }
        return output
    }

    private func processes(at stamp: TimeInterval) -> (names:[String],busy:Bool,known:Bool,parents:[Int32:String]) {
        let count = proc_listallpids(nil,0)
        guard count > 0 && count < 65536 else { return ([],false,false,[:]) }
        var pids = [Int32](repeating:0, count:Int(count) + 128)
        let actual = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard actual > 0, actual < pids.count else { return ([],false,false,[:]) }
        var jobs = [Int32:Job]()
        let me = getuid()
        var use = [Int32:(born:UInt64,total:UInt64)]()
        let dt = stamp - (previousSample ?? stamp)
        for pid in pids.prefix(Int(actual)) where pid > 1 && pid != getpid() {
            var bsd = proc_bsdinfo()
            guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&bsd,Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size,
                  bsd.pbi_uid == me, bsd.pbi_status != SZOMB else { continue }
            let name = withUnsafeBytes(of:&bsd.pbi_name) { String(decoding:$0.prefix(while:{$0 != 0}), as: UTF8.self) }
            let lower = name.lowercased()
            let python = lower.hasPrefix("python")
            var compute = false
            let trackedProcess = Self.workers.contains(lower) || python || ["node","ruby","r","java"].contains(lower)
            if trackedProcess {
                var usage = proc_taskinfo()
                if proc_pidinfo(pid,PROC_PIDTASKINFO,0,&usage,Int32(MemoryLayout<proc_taskinfo>.size)) == MemoryLayout<proc_taskinfo>.size {
                    let total = usage.pti_total_user &+ usage.pti_total_system
                    use[pid] = (bsd.pbi_start_tvsec,total)
                    if let old = lastUse[pid], old.born == bsd.pbi_start_tvsec, total >= old.total, dt > 0 {
                        // Darwin process CPU accounting is in nanoseconds. A short render lull
                        // must not look like completion, nor should a dormant server block forever.
                        compute = Double(total - old.total) / 1e9 / dt > 0.08
                    } else { compute = true }
                } else { compute = true }
            }
            jobs[pid] = Job(pid:pid,parent:Int32(bsd.pbi_ppid),name:name,compute:compute)
        }
        var counts: [String:Int] = [:], parents = [Int32:String]()
        for job in jobs.values {
            let lower = job.name.lowercased()
            if lower == "caffeinate", let parent = jobs[job.parent] { parents[job.pid] = parent.name }
            // An idle GUI left open is not a render. Continue protecting a CLI render
            // even while it is intentionally throttled by its parent process.
            let parent = jobs[job.parent]?.name.lowercased() ?? ""
            let backgroundRender = lower == "blender" && (parent.hasPrefix("python") ||
                ["codex","zsh","sh","bash","fish"].contains(parent))
            if job.compute || backgroundRender { lastBusy = stamp }
            let label: String
            if lower == "blender" { label = "Blender" }
            else if lower.hasPrefix("python") { label = "Python" }
            else if lower == "codex" { label = "Codex" }
            else if Self.workers.contains(lower) || (job.compute && lastUse[job.pid] != nil) { label = job.name }
            else { continue }
            counts[label,default:0] += 1
        }
        lastUse = use
        previousSample = stamp
        let labels = counts.keys.sorted().map { key in (counts[key] ?? 1) > 1 ? "\(key) ×\(counts[key]!)" : key }
        return (labels, lastBusy.map{stamp - $0 < 35} ?? false, !jobs.isEmpty, parents)
    }

    static func assertions(own: Int32?, parents: [Int32:String] = [:]) -> (names:[String],other:Bool,known:Bool) {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
              let rows = raw?.takeRetainedValue() as? [NSNumber:[[String:Any]]] else { return ([],false,false) }
        var names = Set<String>(), other = false
        let types: Set<String> = ["PreventUserIdleSystemSleep","PreventSystemSleep","NoIdleSleepAssertion","NoDisplaySleepAssertion","PreventUserIdleDisplaySleep"]
        for (pid,list) in rows {
            for a in list {
                guard let kind = a["AssertType"] as? String, types.contains(kind),
                      (a["AssertLevel"] as? Int ?? 0) > 0 else { continue }
                if pid.int32Value == own || pid.int32Value == getpid() { names.insert("长任务守护"); continue }
                let name = a["Process Name"] as? String ?? "其他应用"
                if name == "powerd" && (a["AssertName"] as? String ?? "").lowercased().contains("while display is on") { continue }
                if name == "caffeinate", let parent = parents[pid.int32Value] {
                    names.insert("caffeinate（\(parent)）")
                } else { names.insert(name) }
                other = true
            }
        }
        return (names.sorted(),other,true)
    }

    private static func property(_ serviceName: String, _ key: String) -> Any? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching(serviceName))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
    }

    static func idleSeconds() -> TimeInterval? {
        guard let raw = property("IOHIDSystem","HIDIdleTime") as? NSNumber else { return nil }
        let seconds = raw.doubleValue / 1_000_000_000
        return seconds >= 0 && seconds.isFinite ? seconds : nil
    }
    private static func gpuPercent() -> Int? {
        guard let stats = property("IOAccelerator","PerformanceStatistics") as? [String:Any],
              let value = stats["Device Utilization %"] as? Int, (0...100).contains(value) else { return nil }
        return value
    }
    private func cpuPercent() -> Int? {
        var values = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:values) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_,host) }
        let result = withUnsafeMutablePointer(to:&values) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
                host_statistics(host,HOST_CPU_LOAD_INFO,$0,&count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = values.cpu_ticks
        let idle = UInt64(ticks.2)
        let total = UInt64(ticks.0) + UInt64(ticks.1) + idle + UInt64(ticks.3)
        let old = lastTicks
        lastTicks = (idle,total)
        guard let old, total > old.total, idle >= old.idle else { return nil }
        return min(100,max(0,Int((100 * (1 - Double(idle - old.idle) / Double(total - old.total))).rounded())))
    }
    private static func memoryPercent() -> Int? {
        var values = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:values) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_,host) }
        let result = withUnsafeMutablePointer(to:&values) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
                host_statistics64(host,HOST_VM_INFO64,$0,&count)
            }
        }
        let bytes = Double(ProcessInfo.processInfo.physicalMemory)
        guard result == KERN_SUCCESS && bytes > 0 else { return nil }
        let pages = Double(values.active_count) + Double(values.wire_count) + Double(values.compressor_page_count)
        return min(100,max(0,Int((pages*Double(vm_kernel_page_size)*100/bytes).rounded())))
    }
}
