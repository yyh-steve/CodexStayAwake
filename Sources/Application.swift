import AppKit
import SwiftUI
import Darwin

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let model = GuardController()
    private let popover = NSPopover()
    private var status: NSStatusItem?
    private var banner: NSPanel?
    private var bannerToken: UInt = 0
    private var previousIcon = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status = item
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp,.rightMouseUp])
            button.setAccessibilityLabel("长任务守护")
        }
        let content = NSHostingController(rootView: PanelView(model: model, quit: { NSApp.terminate(nil) }))
        content.sizingOptions = [.preferredContentSize]
        popover.contentViewController = content
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = false
        model.onChange = { [weak self] in self?.drawIcon() }
        model.onWarning = { [weak self] text in self?.warn(text) }
        model.onDisabled = { [weak self] in self?.closeBanner() }
        let a = CommandLine.arguments
        model.initialize(enable: a.contains("--enable"),
                         follow: a.contains("--follow"), sleepAfter: a.contains("--sleep-after"),
                         startInactive: a.contains("--daily"))
        drawIcon()
        if !a.contains("--background") {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.18) { [weak self] in self?.show() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
        closeBanner()
        if let status { NSStatusBar.system.removeStatusItem(status) }
    }
    private func drawIcon() {
        guard let button = status?.button else { return }
        let name = model.needsAttention ? "exclamationmark.shield.fill" :
            (model.countingDown ? "timer" : model.enabled ? "bolt.shield.fill" :
                model.mode.watchesTasks || model.mode == .travel ? model.mode.icon : "shield")
        if name != previousIcon {
            let image = NSImage(systemSymbolName: name, accessibilityDescription: "长任务守护") ??
                        NSImage(systemSymbolName: "bolt.circle", accessibilityDescription: "长任务守护")
            image?.isTemplate = true
            button.image = image
            if image == nil { button.title = "守" }
            previousIcon = name
        }
        button.toolTip = "长任务守护 · \(model.mode.title) · \(model.summary)\n\(model.power.source) \(model.power.level) · \(model.networkLabel)" + (model.notice.isEmpty ? "" : "\n\(model.notice)")
    }
    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            guard let button = status?.button else { return }
            let menu = NSMenu()
            for mode in GuardMode.allCases {
                let title: String
                let action: Selector
                switch mode {
                case .daily:
                    guard model.activeMode else { continue }
                    title = "关闭守护"
                    action = #selector(toggle)
                case .smart:
                    let isDefault = !model.activeMode && model.smartDefault
                    title = isDefault ? "开启智能跟随" : "智能跟随 · 完成后解除守护"
                    action = isDefault ? #selector(toggle) : #selector(smart)
                case .travel:
                    title = "出行模式…"
                    action = #selector(travel)
                case .selected:
                    title = "指定 Codex 任务…"
                    action = #selector(tasks)
                case .continuous:
                    guard model.mode != .continuous else { continue }
                    title = "开启持续运行"
                    action = !model.activeMode && !model.smartDefault ? #selector(toggle) : #selector(continuous)
                }
                menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "运行日志", action: #selector(openLog), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出长任务守护", action: #selector(quit), keyEquivalent: "").target = self
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        } else if popover.isShown { popover.performClose(nil) } else { show() }
    }
    @objc private func toggle() { model.activeMode ? model.stop() : model.startDefault() }
    @objc private func continuous() { model.start() }
    @objc private func smart() { model.requestedAction = .release; model.requestedMinutes = 5; model.choose(.smart) }
    @objc private func tasks() { model.draftMode = .selected; show(.tasks) }
    @objc private func travel() { model.enterTravel(); show(.overview) }
    func popoverDidClose(_ notification: Notification) { model.showPanel(false) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func openLog() { model.openLog() }
    private func show(_ page: PanelPage = .overview) {
        guard let button = status?.button else { return }
        closeBanner()
        model.page = page
        model.showPanel(true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
    private func closeBanner() {
        bannerToken &+= 1
        banner?.orderOut(nil)
        banner = nil
    }
    private func warn(_ text: String) {
        guard !popover.isShown, let screen = NSScreen.main else { return }
        closeBanner()
        let version = bannerToken
        let view = NSHostingView(rootView: AlertCard(message: text, close: { [weak self] in self?.closeBanner() }))
        let size = view.fittingSize
        let area = screen.visibleFrame
        let frame = NSRect(x: area.maxX - size.width - 18, y: area.maxY - size.height - 18, width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.setFrame(frame, display: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = view
        banner = panel
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now()+25) { [weak self] in
            if self?.bannerToken == version { self?.closeBanner() }
        }
    }
}

#if !GUARD_TEST
@main struct TaskGuardMain {
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        // An advisory lock only on this user's own per-app file.
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support/长任务守护", isDirectory: true)
        do { try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        catch { fputs("Cannot create local application directory.\n", stderr); exit(1) }
        let file = support.appendingPathComponent("instance.lock")
        let fd = Darwin.open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
        defer { Darwin.close(fd) }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
