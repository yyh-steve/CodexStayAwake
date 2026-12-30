import Network
import SwiftUI

/// Only macOS knows the path state. An available path does not guarantee
/// that any particular service is reachable or that a task has completed.
@MainActor final class GuardNetwork: ObservableObject {
    weak var controller: GuardController?
    private let path = NetworkPath()
    private var prefs: UserDefaults?
    private var observing = false
    private var offlineSince: TimeInterval?
    private var warned = false
    private static let warning = "系统网络已断开，联网后会重新核对任务。"
    @Published private(set) var networkEnabled = true
    @Published private(set) var connected: Bool?
    @Published private(set) var kind = ""

    // Observing the system never needs to hold a mode change open.
    var busy: Bool { false }
    var ready: Bool { !networkEnabled || (observing && connected == true) }
    var needsAttention: Bool { observing && connected == false }
    var networkLabel: String {
        guard networkEnabled else { return "已关闭" }
        guard controller?.enabled == true else { return "守护时检测" }
        switch connected {
        case true?: return "\(kind)已连接"
        case false?: return "未连接"
        case nil: return "等待系统更新"
        }
    }

    func configure(_ defaults: UserDefaults) {
        prefs = defaults
        networkEnabled = defaults.object(forKey: "Network") as? Bool ?? true
    }

    func setNetwork(_ value: Bool) {
        guard value != networkEnabled else { return }
        controller?.resetNetworkCountdown()
        networkEnabled = value
        prefs?.set(value, forKey: "Network")
        controller?.record(value ? "已开启系统网络状态检测" : "已关闭系统网络状态检测")
        if value { start() } else { stop() }
        controller?.onChange?()
    }

    func start() {
        stop()
        guard controller?.enabled == true, networkEnabled else { return }
        observing = true
        #if GUARD_TEST
        if simulated { return }
        #endif
        path.start { [weak self] status, kind in
            self?.receive(status, kind: kind, now: ProcessInfo.processInfo.systemUptime)
        }
    }

    func stop() {
        path.stop()
        observing = false
        connected = nil
        kind = ""
        clearWarning()
    }

    func pause() { stop() }
    func resume() { start() }

    private func clearWarning() {
        offlineSince = nil
        warned = false
        if controller?.notice == Self.warning { controller?.clearNotice() }
    }

    private func receive(_ status: NWPath.Status, kind: String, now: TimeInterval) {
        guard observing else { return }
        let available = status == .satisfied
        guard connected != available || (available && self.kind != kind) else { return }
        let previous = connected
        connected = available
        self.kind = available ? kind : ""
        controller?.resetNetworkCountdown()
        if available {
            clearWarning()
            controller?.record(previous == false ? "连接已恢复 · \(kind)" : "\(kind)已连接")
        } else {
            offlineSince = now
            controller?.record("网络路径不可用")
        }
        controller?.onChange?()
    }

    func tick(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let since = offlineSince, now - since >= 60, !warned, controller?.notice.isEmpty == true else { return }
        warned = true
        controller?.warn(Self.warning)
    }

    #if GUARD_TEST
    private var simulated = false
    func prepareHarness() {
        simulated = true
        networkEnabled = false
    }
    func injectPath(_ status: NWPath.Status, kind: String = "Wi-Fi", now: TimeInterval = 0) {
        precondition(simulated)
        receive(status, kind: kind, now: now)
    }
    func preview(_ state: String) {
        observing = controller?.enabled == true
        guard observing else { return }
        connected = state != "bad" && state != "tasks-alert"
        kind = connected == true ? "Wi-Fi" : ""
        if needsAttention { controller?.warnForPreview(Self.warning) }
    }
    #endif
}

extension PanelView {
    var networkCard: some View {
        let network = model.network
        let color = network.connected == true ? Palette.green :
            (network.needsAttention ? Color.orange : Color.secondary)
        return Card {
            HStack(spacing: 7) {
                Image(systemName: "network").foregroundStyle(color)
                Text("系统网络").fontWeight(.semibold)
                Spacer()
                Text(model.networkLabel).foregroundStyle(color)
            }.font(.system(size: 13, weight: .medium))
            if network.needsAttention && model.mode.watchesTasks {
                Text("已暂停任务收尾，联网后重新核对。").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    var networkSettings: some View {
        Card {
            HStack {
                Text("检测系统网络状态").fontWeight(.medium)
                Spacer()
                Toggle("检测系统网络状态", isOn: Binding(get: { model.network.networkEnabled },
                                                        set: model.network.setNetwork))
                    .labelsHidden().toggleStyle(GuardSwitch())
            }
            Text("仅在守护时读取 macOS 的连接状态，不访问外部网站。断网时暂停任务收尾，恢复后重新计时。")
                .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
