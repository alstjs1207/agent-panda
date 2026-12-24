import AppKit
import SwiftUI

struct DesktopWidgetView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    @Environment(\.openWindow) private var openWindow

    @State private var isCompact = false
    @State private var isPinnedOnTop = true

    private let appColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    private func updateWindowLevel(_ floating: Bool) {
        if let win = NSApp.windows.first(where: { $0.title.contains("위젯") }) {
            win.level = floating ? .floating : .normal
            win.collectionBehavior = [.canJoinAllSpaces, .stationary]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("agent-panda 위젯")
                    .font(.caption.bold())
                Spacer()
                Button {
                    MainWindowReopen.show(using: openWindow)
                } label: {
                    Image(systemName: "house")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .help("메인 홈 열기")
                .accessibilityLabel("메인 홈 열기")

                Button(isCompact ? "확장" : "컴팩트") {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                        isCompact.toggle()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    isPinnedOnTop.toggle()
                    updateWindowLevel(isPinnedOnTop)
                } label: {
                    Image(systemName: isPinnedOnTop ? "pin.fill" : "pin")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(isPinnedOnTop ? Color.accentColor : Color.secondary)
                .help("항상 위 고정")
            }

            Divider()

            if let proposal = monitor.companionProposals.first {
                Button {
                    monitor.presentCompanionProposal(id: proposal.id)
                    openWindow(id: "mini-monitor")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "bubble.left.fill").foregroundStyle(.orange)
                        Text("래서판다가 물어볼 게 있어요 · \(monitor.companionProposals.count)건")
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.caption.bold())
                    .padding(8)
                    .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }

            let chats = WidgetChat.current(in: monitor.agentProcesses)
            let visibleChats = [AgentVendor.gemini, .codex, .claude].compactMap { vendor -> WidgetChat? in
                if let chat = chats.first(where: { $0.id == vendor }) { return chat }
                guard let app = monitor.agentProcesses.first(where: {
                    $0.vendor == vendor && $0.sourceKind == .desktopApp
                }) else { return nil }
                return WidgetChat(process: app, title: "앱 실행 중 · 대화 제목 미확인")
            }
            if visibleChats.isEmpty {
                Text("열린 채팅 없음")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 3) {
                    ForEach(visibleChats) { chat in
                        chatRow(chat)
                    }
                }
            }

            if let error = monitor.navigationError {
                HStack(alignment: .top, spacing: 6) {
                    Text(error).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("닫기") { monitor.navigationError = nil }
                        .buttonStyle(.plain)
                        .font(.caption2)
                }
            }

            if !isCompact {
                Divider()
                LazyVGrid(columns: appColumns, spacing: 8) {
                    ForEach(DataStore.shortcutSlots, id: \.self) { slot in
                        if let app = store.shortcutApp(at: slot) {
                            shortcutTile(app, slot: slot)
                        } else {
                            KbdBadge(text: "⌘\(slot)")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 51)
                                .accessibilityLabel("⌘\(slot) 빈 슬롯")
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(.ultraThinMaterial)
        .onAppear { updateWindowLevel(isPinnedOnTop) }
    }

    private func chatRow(_ chat: WidgetChat) -> some View {
        let vendor = chat.process.vendor
        return Button {
            monitor.acknowledgeWidgetReply(vendor)
            monitor.focusProcess(chat.process)
        } label: {
            HStack(spacing: 7) {
                VendorIconView(vendor: vendor, size: 16)
                Text(vendor.rawValue)
                    .font(.caption2.weight(.semibold))
                    .frame(width: 45, alignment: .leading)
                Text(chat.title)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(chat.title)
        .accessibilityLabel("\(vendor.rawValue), \(chat.title)")
        .accessibilityHint(chat.process.focusActionTooltip)
    }

    private func shortcutTile(_ app: ManagedApp, slot: Int) -> some View {
        let vendor = WidgetReplyObserver.vendor(for: app)
        let completionColor = vendor.flatMap { monitor.pendingWidgetReplies.contains($0) ? $0.accentColor : nil }
        return Button {
            if let vendor { monitor.acknowledgeWidgetReply(vendor) }
            store.recordLaunch(app)
        } label: {
            VStack(spacing: 3) {
                NativeAppIconView(app: app, size: 24)
                HStack(spacing: 4) {
                    Text("⌘\(slot)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Text(app.name).font(.system(size: 10, weight: .medium)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 51)
            .padding(.horizontal, 4)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(completionColor ?? Color.primary.opacity(0.06), lineWidth: completionColor == nil ? 0.8 : 2)
            }
        }
        .buttonStyle(AppTileButtonStyle())
        .accessibilityLabel("⌘\(slot), \(app.name)")
        .accessibilityValue(completionColor == nil ? "" : "새 답변 완료")
    }
}

struct WidgetChat: Identifiable {
    let process: AgentProcess
    let title: String

    var id: AgentVendor { process.vendor }

    static func current(in processes: [AgentProcess]) -> [WidgetChat] {
        let candidates = processes.compactMap { process -> WidgetChat? in
            guard let title = currentTitle(for: process) else { return nil }
            return WidgetChat(process: process, title: title)
        }
        return [AgentVendor.gemini, .codex, .claude].compactMap { vendor in
            candidates.filter { $0.id == vendor }.min { lhs, rhs in
                let left = lhs.process
                let right = rhs.process
                if left.sourceKind != right.sourceKind { return left.sourceKind == .desktopApp }
                let leftActive = left.browserTarget?.isSelected ?? (left.activityState == .working)
                let rightActive = right.browserTarget?.isSelected ?? (right.activityState == .working)
                if leftActive != rightActive { return leftActive }
                if left.lastActiveAt != right.lastActiveAt { return left.lastActiveAt > right.lastActiveAt }
                return left.id < right.id
            }
        }
    }

    private static func currentTitle(for process: AgentProcess) -> String? {
        let title = ChatTurnPreview.snippet(process.chatTopic, limit: 110)
        switch process.sourceKind {
        case .desktopApp:
            guard process.desktopWindowTitle != nil, let title else { return nil }
            let otherViews = ["설정", "환경설정", "사용량 한도", "정보", "settings", "preferences", "usage limits", "about", "claude code"]
            return otherViews.contains(title.lowercased()) ? nil : title
        case .browserTab:
            guard process.browserTarget != nil else { return nil }
            return title ?? "웹 대화"
        case .cli:
            return nil
        }
    }
}
