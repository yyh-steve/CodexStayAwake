import AppKit
import SwiftUI

@main struct Preview {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: ".build",isDirectory:true)
        let cases = ["on", "dark", "off", "bad", "low", "settings", "settings-dark","tasks","tasks-dark","travel","history","grace","smart","smart-tasks","smart-tasks-dark",
                     "off-compare","on-compare","smart-compare","smart-compare-dark","travel-compare","grace-compare","bad-compare",
                     "off-tasks","smart-manual-tasks","tasks-stale","tasks-notify","tasks-alert","tasks-finished","grace-tasks",
                     "standby","standby-tasks","standby-tasks-dark","mixed-tasks","standby-search-tasks","standby-empty-tasks","standby-once-tasks"]
        for state in cases {
            let model = GuardController()
            let fixture = state.replacingOccurrences(of:"-compare",with:"").replacingOccurrences(of:"-tasks",with:"")
            model.preview(fixture)
            if state.hasPrefix("settings") { model.page = .settings }
            if state.contains("tasks") { model.page = .tasks }
            if state == "history" { model.page = .history }
            if state.contains("-compare") { model.comparingModes = true }
            if state == "smart-manual-tasks" { model.draftMode = .selected; model.picks = ["c"] }
            if state == "tasks-stale" { model.picks.insert("unavailable") }
            if state == "tasks-finished" { model.picks = ["c"] }
            if state == "standby-search-tasks" { model.taskQuery = "报表" }
            if state == "standby-empty-tasks" { model.taskQuery = "没有匹配" }
            if state == "standby-once-tasks" { model.requestedRepeat = false }
            if state == "tasks-notify" { model.requestedAction = .notify }
            let content = NSHostingView(rootView: PanelView(model:model,quit:{}))
            let box = NSWindow(contentRect: NSRect(x:0,y:0,width:386,height:600),styleMask:.borderless,backing:.buffered,defer:false)
            box.isReleasedWhenClosed = false
            box.appearance = NSAppearance(named: state.contains("dark") ? .darkAqua : .aqua)
            box.contentView = content
            let fitted = content.fittingSize
            box.setContentSize(fitted)
            content.layoutSubtreeIfNeeded()
            box.displayIfNeeded()
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { fatalError("no bitmap") }
            content.cacheDisplay(in: content.bounds, to: bitmap)
            guard let bytes = bitmap.representation(using: .png, properties: [:]) else {fatalError("no PNG")}
            try bytes.write(to: output.appendingPathComponent("preview-\(state).png"))
            print(state,fitted)
            precondition(fitted.width == 386 && fitted.height < 730 && fitted.height > 280)
            box.close()
        }
    }
}
