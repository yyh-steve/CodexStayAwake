import SwiftUI

extension GuardMode {
    // Keep the overview and the comparison in sync. "解除守护" is distinct
    // from the "仅提醒" option, which leaves the Mac in continuous mode.
    var summary: String {
        switch self {
        case .daily:
            return "不跟随任务，由 macOS 决定何时休眠。"
        case .continuous:
            return "持续防止空闲休眠，适合渲染或下载。\n任务结束后仍会守护，需手动关闭。"
        case .selected:
            return "只跟随勾选的对话，已完成的也能选。\n所选对话有新任务时自动开始守护。"
        case .smart:
            return "自动跟随本机 Codex 的当前任务和新任务。\n解除守护后，下次有任务会自动恢复。"
        case .travel:
            return "停止守护，检查哪些应用仍在阻止休眠。\n装包前可手动让 Mac 睡眠。"
        }
    }
}

struct ModeGuide: View {
    @ObservedObject var model: GuardController
    private var expanded: Bool { model.comparingModes }

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 10 : 6) {
            Button { model.comparingModes.toggle() } label: {
                HStack(spacing: 8) {
                    Label("运行模式", systemImage: "switch.2")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    HStack(spacing: 5) {
                        Text(model.mode.title)
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .padding(.horizontal, 10).frame(minWidth: 96, minHeight: 25)
                    .foregroundStyle(Palette.green)
                    .background(Palette.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 3)
            .accessibilityLabel(expanded ? "收起模式对比" : "对比与切换运行模式")
            .accessibilityValue("当前\(model.mode.title)")
            .help(expanded ? "收起并返回概览" : "查看五种模式的区别，不改变当前模式")

            if expanded {
                VStack(spacing: 0) {
                    ForEach(GuardMode.allCases) { mode in
                        if mode != GuardMode.allCases.first {
                            Divider().padding(.leading, 43).padding(.trailing, 14)
                        }
                        modeRow(mode)
                    }
                }
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.075)))
                .onExitCommand { model.comparingModes = false }
                Label {
                    Text("「切换」立即生效，「设置」需在任务页确认。")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "info.circle") }
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .lineSpacing(2).padding(.horizontal, 3)
            } else {
                Text(model.mode.summary)
                    .font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(.primary.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3)
            }
        }
    }

    private func modeRow(_ mode: GuardMode) -> some View {
        let current = mode == model.mode
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: mode.icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(current ? Palette.green : .secondary)
                .frame(width: 21, height: 23)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(mode.title).font(.system(size: 13.5, weight: .semibold))
                    if current {
                        Label("当前", systemImage: "checkmark")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Palette.green)
                    }
                    Spacer()
                    if mode.watchesTasks || !current {
                        Button { model.selectModeFromOverview(mode) } label: {
                            HStack(spacing: 3) {
                                Text(mode.watchesTasks ? "设置" : "切换")
                                if mode.watchesTasks {
                                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                                }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.green)
                            .frame(minWidth: 54, minHeight: 23)
                            .background(Palette.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel((mode.watchesTasks ? "设置" : "切换到") + mode.title)
                        .accessibilityHint(mode.summary)
                    }
                }.frame(minHeight: 23)
                Text(mode.summary).font(.system(size: 12)).lineSpacing(2)
                    .foregroundStyle(.primary.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11).fill(current ? Palette.green.opacity(0.065) : .clear).padding(3))
    }
}
