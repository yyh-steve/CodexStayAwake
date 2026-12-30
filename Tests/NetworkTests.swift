import AppKit
import Network

/// Exercise the production controller using synthetic path events and virtual time.
/// Only this process's short-lived power assertion touches the system.
@main struct NetworkTests {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Guard-Network-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = GuardController(log: EventLog(directory: directory))
        model.prepareHarness()
        defer { model.shutdown() }
        let network = model.network
        network.setNetwork(true)
        var warnings: [String] = []
        model.onWarning = { warnings.append($0) }
        func sample(_ t: Double, _ state: TurnStatus = .completed) {
            let row = WatchedTurn(id: "a", turnID: "one", name: "test", status: state, updated: 0)
            model.inject(ActivitySnapshot(tasks: [row], readable: true, processesKnown: true,
                                          assertionsKnown: true, idle: 9000, sampledAt: t))
        }

        model.startDefault()
        sample(1000, .running)
        precondition(model.enabled && !network.ready && !network.busy)
        sample(1010)
        precondition(!model.countingDown && model.followLine.contains("网络"))
        network.injectPath(.satisfied)
        sample(1020)
        precondition(model.countingDown && network.ready)
        network.injectPath(.unsatisfied, now: 1030)
        precondition(!model.countingDown && !network.ready && network.needsAttention)
        sample(1030)
        let count = warnings.count
        network.tick(now: 1089)
        precondition(warnings.count == count)
        network.tick(now: 1090)
        network.tick(now: 1100)
        precondition(warnings.count == count + 1)
        network.injectPath(.requiresConnection)
        precondition(!network.ready)
        for t in stride(from: 1040.0, through: 1350, by: 10) {
            sample(t)
            precondition(!model.countingDown && model.enabled)
        }
        network.injectPath(.satisfied)
        precondition(model.notice.isEmpty && network.ready)
        sample(1360)
        precondition(model.followLine.hasPrefix("05:00"))
        sample(1370)
        network.injectPath(.satisfied)
        precondition(model.countingDown)
        network.injectPath(.satisfied, kind: "有线网络")
        precondition(!model.countingDown)
        sample(1380)
        precondition(model.followLine.hasPrefix("05:00"))
        network.pause()
        network.injectPath(.satisfied)
        precondition(!network.ready)
        network.resume()
        precondition(!network.ready)
        sample(1390)
        precondition(!model.countingDown)
        network.injectPath(.satisfied)
        for t in stride(from: 1400.0, through: 1700, by: 10) {
            sample(t)
            precondition(model.enabled && model.countingDown)
        }
        sample(1710)
        precondition(!model.enabled && !network.ready && !network.needsAttention)
        network.injectPath(.unsatisfied)
        precondition(network.connected == nil)
        sample(1720, .running)
        network.injectPath(.unsatisfied)
        sample(1730)
        precondition(!model.countingDown)
        network.setNetwork(false)
        sample(1740)
        precondition(network.ready && model.countingDown && !network.needsAttention)
        network.setNetwork(true)
        precondition(!network.ready && !model.countingDown)
        let text = try String(contentsOf: model.log.file, encoding: .utf8)
        precondition(text.contains("网络路径不可用") && text.contains("连接已恢复"))
        print("PASS system network state, outage, restart, sleep/wake, safe completion, and opt-out.")
    }
}
