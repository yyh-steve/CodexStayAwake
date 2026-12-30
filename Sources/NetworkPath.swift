import Network

/// Listen to macOS path changes without opening a connection. Ignore callbacks
/// delivered after a stop or after a new monitor has replaced the old one.
@MainActor final class NetworkPath {
    private var monitor: NWPathMonitor?

    func start(_ update: @escaping @MainActor (NWPath.Status, String) -> Void) {
        stop()
        let current = NWPathMonitor()
        monitor = current
        current.pathUpdateHandler = { [weak self, weak current] value in
            let kind = value.usesInterfaceType(.wifi) ? "Wi-Fi" :
                (value.usesInterfaceType(.wiredEthernet) ? "有线网络" : "系统网络")
            DispatchQueue.main.async {
                guard let self, let current, self.monitor === current else { return }
                update(value.status, kind)
            }
        }
        current.start(queue: .global(qos: .utility))
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }

    deinit { monitor?.cancel() }
}
