import AppKit
import SwiftUI

enum Palette {
    static let green = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 0.35, green: 0.88, blue: 0.73, alpha: 1)
        }
        return NSColor(srgbRed: 0.015, green: 0.46, blue: 0.36, alpha: 1)
    })
    static let accent = Color(red: 0.015, green: 0.57, blue: 0.43)
    static let card = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ?
            NSColor.white.withAlphaComponent(0.065) : NSColor.white.withAlphaComponent(0.79)
    })
}

struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.075)))
    }
}

struct SmallRow: View {
    let symbol: String
    let title: String
    let value: String
    var tint: Color = .primary
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 16)
                .foregroundColor(.secondary)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 5)
            Text(value).fontWeight(.medium).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.86)
        }.font(.system(size: 12.5))
    }
}

struct SegmentBar<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var body: some View {
        HStack(spacing:2) {
            ForEach(options,id:\.self) { option in
                let selected = option == selection
                Button { selection = option } label: {
                    Text(label(option)).font(.system(size:12.5,weight:selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Palette.green : .secondary)
                        .frame(maxWidth:.infinity,minHeight:25)
                        .background(RoundedRectangle(cornerRadius:7).fill(selected ? Palette.card : .clear))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }.padding(3).background(RoundedRectangle(cornerRadius:10).fill(Color.primary.opacity(0.06)))
    }
}

struct GuardSwitch: ToggleStyle {
    func makeBody(configuration:Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ZStack(alignment:configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? Palette.accent : Color.secondary.opacity(0.4))
                Circle().fill(Color.white).padding(2).shadow(color:.black.opacity(0.15),radius:1,y:1)
            }.frame(width:37,height:22).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityRepresentation {
            Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: GuardController
    var quit: () -> Void
    private var positive: Color { model.enabled ? Palette.green : .secondary }
    private var toggle: Binding<Bool> {
        Binding(get: { model.activeMode }, set: { on in on ? model.startDefault() : model.stop() })
    }
    private var hasMessage: Bool { !model.notice.isEmpty || model.logFailure }
    private var subtitle: String {
        if model.countingDown { return model.mode.title + " · 任务已完成" }
        if model.mode.watchesTasks { return model.followDescription }
        if model.mode == .travel { return "出行模式 · 已解除守护" }
        if model.enabled { return model.mode.title + " · " + model.duration }
        return "日常模式 · 使用系统休眠设置"
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            header
            SegmentBar(options: PanelPage.allCases, selection: $model.page, label: { $0.rawValue })
            if hasMessage { warning }
            if model.countingDown {
                HStack {
                    Label(model.followLine,systemImage:"timer")
                    Spacer()
                    Button("取消，继续运行") { model.start() }.controlSize(.small)
                }.font(.system(size:12,weight:.medium)).foregroundStyle(Palette.green)
            }
            switch model.page {
            case .overview:
                ModeGuide(model: model)
                if !model.comparingModes { dashboard }
            case .tasks: taskPage
            case .history: historyPage
            case .settings: settingsScreen
            }
            Divider()
            HStack(spacing:18) {
                Button { model.openLog() } label: { Label("运行日志",systemImage:"clock.arrow.circlepath") }
                Spacer()
                if model.mode != .travel && !model.comparingModes {
                    Button { model.enterTravel(); model.page = .overview } label: { Label("出行模式",systemImage:"bag") }
                        .help("停止守护，检查仍在执行的工作，不结束其他程序")
                }
                Button("退出",action:quit).help("结束守护并退出，不影响其他应用")
            }.buttonStyle(.plain).font(.system(size:12.5,weight:.medium)).foregroundStyle(.secondary)
        }
        .tint(Palette.accent)
        .padding(.horizontal,16).padding(.top,16).padding(.bottom,14)
        .frame(width:386)
        .fixedSize(horizontal:false,vertical:true)
        .background(Color(nsColor:.windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing:11) {
            ZStack {
                RoundedRectangle(cornerRadius:12,style:.continuous)
                    .fill(LinearGradient(colors: model.activeMode ? [Color(red:0.05,green:0.70,blue:0.55),Color(red:0.00,green:0.43,blue:0.35)] : [.gray.opacity(0.72),.gray],
                                         startPoint:.topLeading,endPoint:.bottomTrailing))
                Image(systemName:model.countingDown ? "timer" : model.mode.icon)
                    .font(.system(size:22,weight:.medium)).foregroundStyle(.white)
            }.frame(width:42,height:42)
            VStack(alignment:.leading,spacing:4) {
                Text("长任务守护").font(.system(size:17.5,weight:.semibold))
                HStack(spacing:5) {
                    Circle().fill(model.needsAttention ? .orange : positive).frame(width:6,height:6)
                    Text(subtitle).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(1)
                        .minimumScaleFactor(0.9).help(subtitle)
                }
            }
            Spacer(minLength:2)
            Toggle("守护开关",isOn:toggle).labelsHidden().toggleStyle(GuardSwitch())
                .controlSize(.regular).disabled(!model.activeMode && model.network.busy)
                .help(model.activeMode ? "关闭守护及任务跟随" : (model.smartDefault ? "开启智能跟随" : "开启持续运行"))
        }.padding(.horizontal,2)
    }

    private var warning: some View {
        HStack(alignment:.top,spacing:7) {
            Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(model.logFailure ? "无法写入运行日志，请检查磁盘空间。" : model.notice)
                .lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            if !model.logFailure {
                Button { model.clearNotice() } label: { Image(systemName:"xmark") }.buttonStyle(.plain).accessibilityLabel("关闭提醒")
            }
        }.font(.system(size:12)).padding(10)
            .background(RoundedRectangle(cornerRadius:10).fill(Color.orange.opacity(0.13)))
    }

    @ViewBuilder private var dashboard: some View {
        if model.mode == .travel { travelCard }
        else { powerCard }
        machineCard
        if model.mode != .travel { networkCard }
        HStack(alignment:.top,spacing:6) {
            Image(systemName:"info.circle").padding(.top,1)
            Text(model.mode == .travel ? "装包前请确认电脑已睡眠并已降温。仍连接电源时，也要留意其他程序的防休眠请求。" :
                 model.enabled ? (model.power.onBattery ? "电池供电时，合盖可能立即睡眠。请接电运行，装包前先进入出行模式。" : "插电合盖时请保持通风。装包前请关闭守护并确认已睡眠。") :
                 model.mode == .smart ? "正在等待本机 Codex 任务，目前允许系统休眠。" :
                 model.mode == .selected ? "正在等待所选对话的新任务，目前允许系统休眠。" :
                 "其他应用仍可能阻止休眠，可在上方查看。")
            .lineSpacing(2).fixedSize(horizontal:false,vertical:true)
        }.font(.system(size:12)).foregroundStyle(.secondary).padding(.horizontal,3)
    }
    private var powerCard: some View {
        Card {
            HStack(spacing:6) {
                Image(systemName:model.power.plugged == true ? "bolt.fill" : "battery.50percent")
                    .foregroundStyle(model.power.warning ? Color.orange : positive)
                Text(model.power.source + (model.watts.map { " · \($0) W" } ?? "")).fontWeight(.semibold)
                Text("·  " + model.power.lid).font(.system(size:12)).foregroundStyle(.secondary)
                Spacer()
                Text(model.power.level).monospacedDigit().fontWeight(.semibold)
            }.font(.system(size:14))
            GeometryReader { geo in
                ZStack(alignment:.leading) {
                    Capsule().fill(Color.secondary.opacity(0.13))
                    Capsule().fill(model.power.warning ? Color.orange : (model.enabled ? Palette.accent : .gray))
                        .frame(width:max(0,geo.size.width * CGFloat(model.power.percent ?? 0) / 100))
                    Rectangle().fill(Color(nsColor:.windowBackgroundColor)).frame(width:2)
                        .offset(x:geo.size.width * 0.30)
                }
            }.frame(height:6).accessibilityHidden(true)
            HStack {
                Text(model.summary).fontWeight(.medium).foregroundStyle(positive)
                Spacer()
                Text("用电池时 35% 提醒，低于 30% 请求睡眠").foregroundStyle(.secondary)
            }.font(.system(size:11.5)).lineLimit(1).minimumScaleFactor(0.86)
        }
    }
    private var travelCard: some View {
        Card {
            Label("本工具已停止守护",systemImage:"checkmark.shield").font(.system(size:14,weight:.semibold))
            Text("当前\(model.power.lid)，\(model.power.source) · \(model.power.level)。睡眠会暂停本地工作，在线连接可能断开。")
                .font(.system(size:12)).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if model.travelConfirm {
                HStack {
                    Button("取消") { model.travelConfirm = false }
                    Spacer()
                    Button("确认请求睡眠") { model.confirmTravelSleep() }.buttonStyle(.borderedProminent)
                }
            } else {
                HStack {
                    Button("返回日常模式") { model.stop() }
                    Spacer()
                    Button("让 Mac 睡眠…") { model.travelConfirm = true }
                }
            }
        }
    }
    private func statCell(_ label:String, _ percentage:Int?, _ color:Color) -> some View {
        HStack(spacing:5) {
            Text(label).foregroundStyle(.secondary)
            Text(percentage.map { "\($0)%" } ?? "—").fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
        }.font(.system(size:12.5))
    }
    private var machineCard: some View {
        let info = model.activity
        let work = info.processesKnown ? (info.jobs.isEmpty ? "未发现常用计算进程" : info.jobs.joined(separator:" · ")) : "采集中"
        let leases = info.assertionsKnown ? (info.assertions.isEmpty ? "未发现" : info.assertions.joined(separator:" · ")) : "采集中"
        return Card {
            HStack {
                statCell("CPU",info.cpu,.primary)
                Spacer()
                statCell("GPU",info.gpu,.primary)
                Spacer()
                statCell("内存",info.memory,.primary)
                Spacer()
                Label(model.power.thermalText,systemImage:"thermometer.medium")
                    .font(.system(size:12,weight:.medium)).foregroundStyle(model.cooling ? .orange : Palette.green)
            }.help("内存按活跃、有线和压缩内存估算。GPU 为系统公布的设备利用率。")
            Divider()
            SmallRow(symbol:"cpu",title:"相关进程",value:work).help(work)
            HStack(alignment:.top,spacing:8) {
                Image(systemName:"moon.zzz").frame(width:16).foregroundStyle(.secondary)
                Text("阻止休眠").foregroundStyle(.secondary)
                Spacer(minLength:3)
                Text(leases).fontWeight(.medium).multilineTextAlignment(.trailing)
                    .lineLimit(3).fixedSize(horizontal:false,vertical:true).help(leases)
            }.font(.system(size:12.5))
            Button {
                model.page = .tasks
            } label: {
                HStack {
                    Image(systemName:"checklist").frame(width:16)
                    Text(info.readable ? "Codex · \(info.active.count) 个任务执行中" : "Codex · 待确认")
                    Spacer()
                    Text("管理任务")
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
                }.font(.system(size:12.5,weight:.medium)).foregroundStyle(Palette.green).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private func taskRow(_ row: WatchedTurn) -> some View {
        let manual = model.draftMode == .selected
        let picked = manual && model.picks.contains(row.id)
        let tracked = model.followedIDs.contains(row.id)
        let pending = model.awaitingNewTurn(row.id)
        let actionable = manual && (row.canSelect || picked)
        let label = HStack(spacing:9) {
            if manual {
                if actionable {
                    Image(systemName: !row.canSelect ? "minus.circle" : picked ? "checkmark.square.fill" : "square")
                        .font(.system(size:14)).foregroundStyle(picked ? Palette.green : .secondary)
                        .frame(width:16)
                } else {
                    Color.clear.frame(width:16,height:1)
                }
            }
            Text(row.name).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(row.status.active || (manual && row.canSelect) ? .primary : .secondary)
            Spacer(minLength:2)
            if tracked {
                Image(systemName:pending ? "clock" : "bolt.shield").foregroundStyle(Palette.green)
                    .accessibilityLabel(pending ? "等待新任务" : "已纳入守护")
            }
            Text(row.status.title).font(.system(size:11.5,weight:.medium))
                .foregroundStyle(row.status.active ? Palette.green : (row.status == .completed ? .secondary : .orange))
        }.font(.system(size:12.5)).padding(.vertical,5).contentShape(Rectangle())
        let detail = row.name + " · " + row.status.title + " · " + String(row.id.suffix(5)) +
            (pending ? " · 等待新任务" : tracked ? " · 已纳入守护" : "")
        if actionable {
            Button {
                if picked { model.picks.remove(row.id) }
                else if row.canSelect { model.picks.insert(row.id) }
            } label: { label }
            .buttonStyle(.plain)
            .help(detail + (picked ? " · 点按取消选择" : row.status == .completed ? " · 可提前选择，等待新任务" : " · 点按选择"))
            .accessibilityValue(picked ? "已选择" : "未选择")
            .accessibilityAddTraits(picked ? [.isSelected] : [])
        } else {
            label.accessibilityElement(children: .combine).help(detail)
        }
    }
    private var taskPrompt: String {
        if model.draftMode == .smart {
            return "自动跟随本机 Codex 的所有进行中任务，无需勾选。开新对话或在旧对话里继续发消息，都会自动跟随。"
        }
        if model.enabled, let chosen = model.activity.selection(model.picks),
           chosen.allSatisfy({ $0.status == .completed }) {
            return "所选对话均已完成。应用后将解除当前守护，等所选对话有新任务时再自动开启。"
        }
        return "只跟随勾选的对话。已完成的对话也能选，等有新任务时再守护。等待期间允许系统休眠。"
    }
    private var finishExplanation: String {
        switch model.requestedAction {
        case .notify:
            return "完成后只提醒，随后转为持续运行，需手动关闭守护。"
        case .sleep:
            return "至少 5 分钟无人操作，且无其他工作和防休眠请求时才会请求睡眠。仍在使用时仅解除守护。"
        case .release:
            let next = model.draftMode == .smart ? "下次有任务会自动开启守护。" : model.requestedRepeat ? "" : "随后回到日常模式。"
            return "其他任务仍在运行时会继续守护。解除后由 macOS 决定何时休眠。" + next
        }
    }
    private var appliedSummary: String {
        let prefix = "当前生效 · " + model.mode.title
        guard model.mode.watchesTasks else { return prefix + " · 点「开启\(model.draftMode.title)」后切换" }
        let tail = model.mode == .selected && model.completionAction == .release
            ? (model.repeatSelection ? " · 继续跟随" : " · 仅本轮") : ""
        return prefix + " · 完成后 \(model.delayMinutes) 分钟\(model.completionAction.title)" + tail
    }
    private var taskSearch: some View {
        HStack(spacing:5) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索本机 Codex 对话",text:$model.taskQuery)
                .textFieldStyle(.plain)
            if !model.taskQuery.isEmpty {
                Button { model.taskQuery = "" } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
        }.font(.system(size:12)).padding(.horizontal,7).frame(height:24)
            .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:6))
    }
    @ViewBuilder private var taskLegend: some View {
        if model.draftMode == .selected && !model.unavailablePicks.isEmpty {
            HStack {
                Label("\(model.unavailablePicks.count) 个已选对话暂不可用",systemImage:"exclamationmark.circle")
                Spacer()
                Button("移除不可用项") { model.picks.subtract(model.unavailablePicks) }
                    .buttonStyle(.plain).foregroundStyle(Palette.green)
            }.font(.system(size:11.5)).foregroundStyle(.secondary)
        } else if !model.followedIDs.isEmpty {
            HStack(spacing:15) {
                if model.enabled { Label("已纳入守护",systemImage:"bolt.shield") }
                if model.mode == .selected && model.followedIDs.contains(where: model.awaitingNewTurn) {
                    Label("等待新任务",systemImage:"clock")
                }
            }.font(.system(size:11.5)).foregroundStyle(Palette.green)
        }
    }
    @ViewBuilder private var taskPage: some View {
        Card {
            SegmentBar(options: [GuardMode.selected, .smart], selection: $model.draftMode, label: { $0.title })
            Text(taskPrompt).font(.system(size:12)).foregroundStyle(.secondary)
                .lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                if model.draftMode == .selected { taskSearch }
                else {
                    Text("本机 Codex").font(.system(size:13,weight:.semibold))
                    Spacer()
                }
                Text(model.draftMode == .selected ? "已选 \(model.picks.count) 个" : "进行中 \(model.activity.active.count) 个")
                    .font(.system(size:12)).foregroundStyle(.secondary).fixedSize()
                Button { model.requestSample() } label: { Image(systemName:"arrow.clockwise") }
                    .buttonStyle(.plain).accessibilityLabel("刷新任务")
            }
            if model.activity.readable {
                let rows = model.listedTasks
                let height: CGFloat = hasMessage && model.countingDown ? 86 : model.draftMode == .selected ? 125 : 142
                if rows.isEmpty {
                    Text(model.activity.tasks.isEmpty ? "尚未发现本地对话" : "没有匹配的对话")
                        .font(.system(size:12.5)).foregroundStyle(.secondary)
                        .frame(maxWidth:.infinity,minHeight:height)
                } else {
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(rows) { row in taskRow(row) }
                        }.padding(.trailing,5)
                    }.frame(height:height).id(model.taskQuery)
                }
                taskLegend
            } else {
                Text("无法核对本地任务，暂不自动睡眠。")
                    .font(.system(size:12.5)).foregroundStyle(.secondary).frame(maxWidth:.infinity,minHeight:88)
            }
        }
        Card {
            HStack {
                Text("完成后").fontWeight(.medium)
                Picker("完成后",selection:$model.requestedAction) {
                    ForEach(FinishAction.allCases) { action in Text(action.title).tag(action) }
                }.labelsHidden().fixedSize()
                Spacer(minLength:5)
                Text("延迟").foregroundStyle(.secondary)
                Picker("延迟时间",selection:$model.requestedMinutes) {
                    ForEach([1,5,10,15,30],id:\.self) { n in Text("\(n) 分钟").tag(n) }
                }.labelsHidden().fixedSize()
            }.font(.system(size:12.5))
            if model.draftMode == .selected && model.requestedAction == .release {
                Toggle("解除守护后继续跟随所选对话",isOn:$model.requestedRepeat)
                    .toggleStyle(.checkbox).font(.system(size:12.5))
            }
            Text(finishExplanation)
                .font(.system(size:12)).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Text(appliedSummary)
                .font(.system(size:11.5,weight:.medium)).foregroundStyle(Palette.green)
            HStack {
                if model.mode.watchesTasks {
                    Button("结束跟随") { model.stop() }
                } else {
                    Button("持续运行") { model.start();model.page = .overview }.disabled(model.mode == .continuous)
                }
                Spacer()
                Button(model.mode == model.draftMode ? "应用更改" : "开启" + model.draftMode.title) {
                    if model.choose(model.draftMode) { model.page = .overview }
                }.buttonStyle(.borderedProminent).disabled(!model.canApplyDraft || model.network.busy)
            }
        }
    }

    @ViewBuilder private var historyPage: some View {
        Card {
            HStack {
                Text("最近 24 小时").fontWeight(.semibold)
                Spacer()
                Button { model.loadReport() } label: { Image(systemName:"arrow.clockwise") }
                    .buttonStyle(.plain).accessibilityLabel("刷新记录")
            }
            HStack(spacing:8) {
                statCount("网络异常",model.recentReport.outages)
                Spacer()
                statCount("恢复",model.recentReport.recoveries)
                Spacer()
                statCount("睡眠通知",model.recentReport.sleeps)
                Spacer()
                statCount("任务收尾",model.recentReport.finishes)
            }
        }
        Card {
            if model.recentReport.events.isEmpty {
                Text("还没有本地记录").foregroundStyle(.secondary).frame(maxWidth:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:13) {
                        ForEach(model.recentReport.events) { event in
                            HStack(alignment:.top,spacing:9) {
                                Text(event.time).monospacedDigit().font(.system(size:11.5)).foregroundStyle(.secondary)
                                Text(event.text).font(.system(size:12.5)).lineSpacing(2)
                                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    }.padding(.trailing,6)
                }.frame(height:238)
            }
        }
        Text("仅统计工具运行期间记录的事件。睡眠通知也可能来自允许继续工作的后台唤醒状态。")
            .font(.system(size:12)).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }

    private func statCount(_ name:String,_ number:Int) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(String(number)).font(.system(size:20,weight:.semibold)).monospacedDigit()
            Text(name).font(.system(size:11.5)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var settingsScreen: some View {
        networkSettings
        Card {
            HStack {
                Text("打开应用时智能跟随").fontWeight(.medium)
                Spacer()
                Toggle("默认智能跟随",isOn:Binding(get:{model.smartDefault},set:model.setSmartDefault))
                    .labelsHidden().toggleStyle(GuardSwitch())
            }
            Text("跟随本机 Codex，完成 5 分钟后解除守护。")
                .font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                Text("合盖断电时自动进入出行模式").fontWeight(.medium)
                Spacer()
                Toggle("合盖断电保护",isOn:Binding(get:{model.travelOnBattery},set:model.setTravelOnBattery))
                    .labelsHidden().toggleStyle(GuardSwitch())
            }
            Text("开启后，守护期间若同时合盖且使用电池，将解除守护并请求睡眠。意外断电也可能暂停任务。")
                .font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Divider()
            Text("用电池时 35% 提醒，低于 30% 请求睡眠。温度危急时解除保护，连续守护 12 小时会提醒。")
                .font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
        }
        Text("重启后请手动打开应用。日志不保存对话正文。")
            .font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
    }
}

struct AlertCard: View {
    let message: String
    let close: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill").font(.system(size: 24)).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("长任务守护").font(.system(size: 13, weight: .semibold))
                Text(message).font(.system(size: 12.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.plain)
        }.padding(15).frame(width: 338).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
