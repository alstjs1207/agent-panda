import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    init?(hex: String) {
        var c = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.hasPrefix("#") { c.removeFirst() }
        guard c.count == 6, let rgb = UInt64(c, radix: 16) else { return nil }
        self.init(
            red: Double((rgb & 0xFF0000) >> 16) / 255.0,
            green: Double((rgb & 0x00FF00) >> 8) / 255.0,
            blue: Double(rgb & 0x0000FF) / 255.0
        )
    }
}

// MARK: - Shared Animation & Design Primitives

struct PulseStatusDot: View {
    let color: Color
    let active: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            if active {
                Circle()
                    .fill(color.opacity(0.45))
                    .frame(width: 9, height: 9)
                    .scaleEffect(pulse ? 2.2 : 1.0)
                    .opacity(pulse ? 0.0 : 0.75)
                    .animation(.easeOut(duration: 1.5).repeatForever(autoreverses: false), value: pulse)
            }
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
        .frame(width: 14, height: 14)
        .onAppear {
            if active { pulse = true }
        }
        .onChange(of: active) { _, newValue in
            pulse = newValue
        }
    }
}

struct InteractiveCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var accent: Color = .accentColor
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.76),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHovering ? accent.opacity(0.45) : Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
            )
            .animation(.easeOut(duration: 0.14), value: isHovering)
            .onHover { isHovering = $0 }
    }
}

struct StaggerAppearModifier: ViewModifier {
    let index: Int
    func body(content: Content) -> some View {
        content
    }
}

extension View {
    func interactiveCard(cornerRadius: CGFloat = 14, accent: Color = .accentColor) -> some View {
        modifier(InteractiveCardModifier(cornerRadius: cornerRadius, accent: accent))
    }

    func staggerAppear(_ index: Int) -> some View {
        modifier(StaggerAppearModifier(index: index))
    }
}

/// 스트림덱 키캡처럼 눌림·반동 모션을 주는 경량 버튼 스타일
struct AppTileButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.955
    var pressOffsetY: CGFloat = 1.5

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .offset(y: configuration.isPressed ? pressOffsetY : 0)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// 코덱스 전용 커스텀 코드 엠블럼 아이콘 (>_ + 인디고-시안 그라데이션)
struct CodexBadgeView: View {
    var size: CGFloat = 36
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "1E1B4B") ?? .indigo, Color(hex: "4F46E5") ?? .indigo, Color(hex: "06B6D4") ?? .cyan],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: max(0.8, size * 0.03))
            HStack(spacing: size * 0.04) {
                Image(systemName: "chevron.right")
                    .font(.system(size: size * 0.34, weight: .heavy, design: .monospaced))
                RoundedRectangle(cornerRadius: size * 0.04, style: .continuous)
                    .frame(width: size * 0.22, height: max(2, size * 0.08))
                    .offset(y: size * 0.13)
            }
            .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct VendorIconView: View {
    let vendor: AgentVendor
    var size: CGFloat = 32
    var body: some View {
        if vendor == .codex {
            CodexBadgeView(size: size)
        } else {
            Image(systemName: vendor.symbolName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(vendor.accentColor, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        }
    }
}

struct NativeAppIconView: View {
    let app: ManagedApp
    var size: CGFloat = 36

    var body: some View {
        if app.name.lowercased().contains("codex") {
            CodexBadgeView(size: size)
        } else if let img = AppLauncher.icon(for: app) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        } else {
            Image(systemName: app.symbolName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(
                    LinearGradient(
                        colors: [app.accentColor, app.accentColor.opacity(0.78)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                )
        }
    }
}

struct KbdBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
    }
}

// MARK: - Navigation Tabs

enum SidebarTab: String, CaseIterable, Identifiable {
    case home = "홈"
    case chats = "채팅 · 프로세스"
    case apps = "앱 · 단축키"
    case mini = "3.5\" 미니 모니터"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .chats: return "bubble.left.and.bubble.right"
        case .apps: return "square.grid.3x3.fill"
        case .mini: return "rectangle.inset.filled"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var hotkeys = GlobalHotkeyManager.shared

    @State private var selectedTab: SidebarTab = .home
    @State private var searchText = ""
    @State private var showQuickAdd = false
    @State private var showCmdPalette = false
    @State private var showPromptHub = false
    @State private var showNewSession = false
    @State private var showReloadStoreAlert = false

    private var waitingCount: Int {
        monitor.agentProcesses.filter { $0.activityState == .waiting }.count
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(SidebarTab.allCases, selection: $selectedTab) { tab in
                    HStack(spacing: 8) {
                        Label(tab.rawValue, systemImage: tab.icon)
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        if tab == .chats && !monitor.agentProcesses.isEmpty {
                            Text("\(monitor.agentProcesses.count)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.primary.opacity(0.1), in: Capsule())
                        } else if tab == .apps {
                            Text("DECK")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        } else if tab == .mini {
                            Text("HUD")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.green.opacity(0.16), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(tab)
                }
                .listStyle(.sidebar)

                SettingsLink { Label("설정", systemImage: "gearshape") }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 8)

                // Subtle bottom live status card
                VStack(alignment: .leading, spacing: 6) {
                    if let waiting = monitor.agentProcesses.first(where: { $0.activityState == .waiting }) {
                        Button { monitor.focusProcess(waiting) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    PulseStatusDot(color: .orange, active: true)
                                    Text("응답 대기 \(waitingCount)건")
                                        .font(.caption.bold())
                                        .foregroundStyle(.orange)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(.orange)
                                }
                                Text("\(waiting.vendor.rawValue) · \(waiting.sourceBadge)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.28), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    } else {
                        HStack(spacing: 6) {
                            PulseStatusDot(color: monitor.agentProcesses.isEmpty ? .gray : .green, active: !monitor.agentProcesses.isEmpty)
                            Text(monitor.agentProcesses.isEmpty ? "실행 중인 AI 없음" : "AI \(monitor.agentProcesses.count)개 활성")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            KbdBadge(text: hotkeys.shortcut.displayName)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            Group {
                switch selectedTab {
                case .home:
                    HomeScreen(
                        searchText: searchText,
                        onSeeAllChats: { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selectedTab = .chats } },
                        openMini: { openWindow(id: "mini-monitor") },
                        openQuickAdd: { showQuickAdd = true }
                    )
                case .chats:
                    ChatsAndProcessesScreen(searchText: searchText)
                case .apps:
                    ShortcutDeckScreen(showQuickAdd: $showQuickAdd, searchText: searchText)
                case .mini:
                    MiniMonitorLaunchScreen(openMini: { openWindow(id: "mini-monitor") })
                }
            }
            .frame(minWidth: 760, minHeight: 560)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let error = store.persistenceError {
                    HStack(alignment: .top, spacing: 10) {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .textSelection(.enabled)
                        Spacer()
                        if store.isSaveBlocked {
                            Button("파일 다시 읽기") { showReloadStoreAlert = true }
                        } else {
                            Button("저장 다시 시도") { store.save() }
                        }
                    }
                    .padding(12)
                    .background(.orange.opacity(0.14))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.84), value: selectedTab)
            .searchable(text: $searchText, prompt: "앱, AI 프로세스, 채팅 검색 (⌘K)")
            .toolbar {
                ToolbarItemGroup {
                    Button { showNewSession = true } label: {
                        Label("새 세션 (⌘N)", systemImage: "paperplane.fill")
                    }
                    .keyboardShortcut("n", modifiers: .command)

                    Button { showPromptHub = true } label: {
                        Label("프롬프트 (⌘P)", systemImage: "sparkles")
                    }
                    .keyboardShortcut("p", modifiers: .command)

                    Button { showCmdPalette = true } label: {
                        Label("빠른 실행 (⌘K)", systemImage: "command")
                    }
                    .keyboardShortcut("k", modifiers: .command)

                    Button { openWindow(id: "desktop-widget") } label: {
                        Label("위젯 (⌘D)", systemImage: "rectangle.3.group")
                    }
                    .keyboardShortcut("d", modifiers: .command)

                    Button { openWindow(id: "mini-monitor") } label: {
                        Label("3.5\" HUD (⌘M)", systemImage: "rectangle.inset.filled")
                    }
                    .keyboardShortcut("m", modifiers: .command)

                    Button { monitor.refresh() } label: {
                        Label("스캔", systemImage: "arrow.clockwise")
                    }

                    Button { showQuickAdd = true } label: {
                        Label("앱 추가", systemImage: "plus")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let error = store.appLaunchError ?? monitor.navigationError {
                HStack(spacing: 8) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                    Spacer()
                    Button("닫기") {
                        if store.appLaunchError != nil { store.appLaunchError = nil }
                        else { monitor.navigationError = nil }
                    }
                }
                .padding(10)
                .background(.orange.opacity(0.16))
            }
        }
        .sheet(isPresented: $showQuickAdd) { QuickAddAppSheet() }
        .sheet(isPresented: $showCmdPalette) { CommandPaletteSheet(openMini: { openWindow(id: "mini-monitor") }) }
        .sheet(isPresented: $showPromptHub) { PromptHubSheet() }
        .sheet(isPresented: $showNewSession) { NewAgentSessionSheet() }
        .alert("저장 파일을 다시 읽을까요?", isPresented: $showReloadStoreAlert) {
            Button("취소", role: .cancel) {}
            Button("다시 읽기") { store.load() }
        } message: {
            Text("파일을 성공적으로 읽으면 현재 창의 미저장 변경 사항은 파일에 있는 내용으로 바뀝니다.")
        }
        .onAppear { MainWindowReopen.register(openWindow) }
    }
}

// MARK: - 1. Home Screen (Sleek Command Center)

struct HomeScreen: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    let searchText: String
    let onSeeAllChats: () -> Void
    let openMini: () -> Void
    let openQuickAdd: () -> Void

    @State private var expandedHomeVendors: Set<AgentVendor> = []

    private var displayVendors: [AgentVendor] {
        var base: [AgentVendor] = [.gemini, .codex, .claude]
        for proc in monitor.agentProcesses where !base.contains(proc.vendor) {
            base.append(proc.vendor)
        }
        // 최신 실행·활동 순으로 홈 카드도 우선 배치 (비활성 벤더는 뒤로)
        return base.sorted { lhs, rhs in
            let lProcs = monitor.agentProcesses.filter { $0.vendor == lhs }
            let rProcs = monitor.agentProcesses.filter { $0.vendor == rhs }
            if lProcs.isEmpty != rProcs.isEmpty { return !lProcs.isEmpty }
            let lLatest = lProcs.map(\.lastActiveAt).max() ?? .distantPast
            let rLatest = rProcs.map(\.lastActiveAt).max() ?? .distantPast
            if abs(lLatest.timeIntervalSince(rLatest)) > 1.0 { return lLatest > rLatest }
            return lhs.rawValue < rhs.rawValue
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // Header with live status pill
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("홈").font(.system(size: 24, weight: .bold))
                            HStack(spacing: 6) {
                                PulseStatusDot(
                                    color: monitor.agentProcesses.isEmpty ? .gray : .green,
                                    active: !monitor.agentProcesses.isEmpty
                                )
                                Text(monitor.agentProcesses.isEmpty ? "감지 대기 중" : "AI \(monitor.agentProcesses.count)개 활성")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(monitor.agentProcesses.isEmpty ? Color.secondary : Color.green)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background((monitor.agentProcesses.isEmpty ? Color.gray : Color.green).opacity(0.12), in: Capsule())
                        }
                        Text("이 Mac에서 실제로 감지된 AI 프로세스·브라우저 탭·로컬 세션만 표시합니다.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("3.5\" 미니 모니터", action: openMini)
                        .buttonStyle(.bordered)
                    Button("앱 추가", action: openQuickAdd)
                        .buttonStyle(.borderedProminent)
                }
                .staggerAppear(0)

                // Section 1: Active AI Agents grouped by vendor
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("진행 중인 AI 에이전트").font(.headline)
                        Spacer()
                        Button("전체 보기 ›", action: onSeeAllChats)
                            .buttonStyle(.plain)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 225), spacing: 14)], spacing: 14) {
                        ForEach(Array(displayVendors.enumerated()), id: \.element) { idx, vendor in
                            let procs = monitor.agentProcesses.filter { $0.vendor == vendor }
                            let waiting = procs.filter { $0.activityState == .waiting }.count
                            let isShowingAll = expandedHomeVendors.contains(vendor)
                            let visibleProcs = isShowingAll ? procs : Array(procs.prefix(5))
                            let hiddenCount = max(0, procs.count - 5)

                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 10) {
                                    VendorIconView(vendor: vendor, size: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(vendor.rawValue).font(.subheadline.bold())
                                        Text(procs.isEmpty
                                             ? (monitor.isScanning ? "감지 중…" : "실행 중인 앱·세션 없음")
                                             : "\(procs.count)개 실행 감지")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if !procs.isEmpty {
                                        Text(waiting > 0 ? "대기 \(waiting)" : "실행 중")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 8).padding(.vertical, 3)
                                            .background((waiting > 0 ? Color.orange : Color.green).opacity(0.16), in: Capsule())
                                            .foregroundStyle(waiting > 0 ? .orange : .green)
                                    }
                                }

                                if procs.isEmpty {
                                    Text(monitor.isScanning ? "앱과 프로세스를 확인하고 있습니다." : "터미널 또는 앱을 열면 자동 감지됩니다.")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .padding(.vertical, 6)
                                } else {
                                    VStack(spacing: 7) {
                                        ForEach(visibleProcs) { proc in
                                            Button { monitor.focusProcess(proc) } label: {
                                                HStack(spacing: 8) {
                                                    PulseStatusDot(color: proc.activityState.color, active: proc.activityState.isLiveWork)
                                                    VStack(alignment: .leading, spacing: 3) {
                                                        Text(proc.displayTitle)
                                                            .font(.caption.weight(.semibold))
                                                            .foregroundStyle(.primary)
                                                            .lineLimit(1)
                                                        HStack(spacing: 5) {
                                                            Text(proc.sourceBadge)
                                                                .font(.system(size: 10, weight: .medium))
                                                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                                                .background(vendor.accentColor.opacity(0.14), in: Capsule())
                                                                .foregroundStyle(vendor.accentColor)
                                                            if let branch = proc.gitBranch {
                                                                Text("⎇ \(branch)")
                                                                    .font(.system(size: 10, design: .monospaced))
                                                                    .foregroundStyle(.secondary)
                                                                    .lineLimit(1)
                                                            } else if let proj = proc.projectName {
                                                                Text(proj)
                                                                    .font(.system(size: 10))
                                                                    .foregroundStyle(.secondary)
                                                                    .lineLimit(1)
                                                            }
                                                        }
                                                    }
                                                    Spacer()
                                                    Text("이동")
                                                        .font(.system(size: 10, weight: .semibold))
                                                        .foregroundStyle(vendor.accentColor)
                                                }
                                                .padding(.horizontal, 9).padding(.vertical, 7)
                                                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .help(proc.focusActionTooltip)
                                        }

                                        if hiddenCount > 0 {
                                            Button {
                                                if isShowingAll {
                                                    expandedHomeVendors.remove(vendor)
                                                } else {
                                                    expandedHomeVendors.insert(vendor)
                                                }
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Text(isShowingAll ? "접기" : "+ \(hiddenCount)개 더보기")
                                                        .font(.caption2.weight(.semibold))
                                                    Image(systemName: isShowingAll ? "chevron.up" : "chevron.down")
                                                        .font(.system(size: 9, weight: .bold))
                                                }
                                                .foregroundStyle(vendor.accentColor)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 6)
                                                .background(vendor.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .interactiveCard(cornerRadius: 16, accent: vendor.accentColor)
                        }
                    }
                }

                // Section 1.5: Per-Agent Real Usage Telemetry
                AgentUsageSectionView()
                    .staggerAppear(4)

                // Section 2: Desktop / Web Apps (우선순위 순 정렬)
                let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                let desktopApps = monitor.sortAppsByPriority(store.apps.filter {
                    $0.isPinned && $0.launchKind != .cliCommand && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q))
                })
                let cliApps = monitor.sortAppsByPriority(store.apps.filter {
                    $0.isPinned && $0.launchKind == .cliCommand && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q))
                })

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("앱으로 이동").font(.headline)
                        Text("우선순위 순")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                        Spacer()
                        KbdBadge(text: "⌘1 ~ ⌘5")
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 12)], spacing: 12) {
                        ForEach(desktopApps) { app in
                            HomeAppTile(app: app, isRunning: monitor.isAppRunning(app)) {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                    store.recordLaunch(app)
                                }
                            }
                        }
                    }
                }

                // Section 3: CLI / Terminal (우선순위 순 정렬)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("CLI / 터미널로 이동").font(.headline)
                        Text("우선순위 순")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                        Spacer()
                        KbdBadge(text: "⌘6 ~ ⌘8")
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 215), spacing: 12)], spacing: 12) {
                        ForEach(cliApps) { app in
                            HomeCliTile(app: app, isRunning: monitor.isAppRunning(app)) {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                    store.recordLaunch(app)
                                }
                            }
                        }
                    }
                }
            }
            .padding(26)
        }
    }
}

// MARK: - 2. Unified Chats & Live Processes Screen

struct ChatsAndProcessesScreen: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    let searchText: String

    @State private var viewMode: Int = 0 // 0 = 앱별 그룹, 1 = 전체 리스트
    @State private var expandedLimitVendors: Set<AgentVendor> = []
    @State private var collapsedVendors: Set<AgentVendor> = []
    @State private var showAllLocalLogs: Bool = false
    @State private var newTitle = ""
    @State private var newVendor: AgentVendor = .gemini
    @State private var newNextStep = ""
    @State private var geminiChat: GeminiChatSource?

    private var filteredProcesses: [AgentProcess] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return monitor.agentProcesses.filter {
            q.isEmpty ||
            $0.displayTitle.localizedCaseInsensitiveContains(q) ||
            $0.name.localizedCaseInsensitiveContains(q) ||
            $0.sourceBadge.localizedCaseInsensitiveContains(q) ||
            ($0.recentChatTitle?.localizedCaseInsensitiveContains(q) ?? false) ||
            ($0.chatTurn.question?.localizedCaseInsensitiveContains(q) ?? false) ||
            ($0.projectName?.localizedCaseInsensitiveContains(q) ?? false) ||
            $0.commandLine.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredLocalSessions: [DetectedLocalSession] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatNavigation.recordings(monitor.detectedLocalSessions, representedBy: filteredProcesses).filter {
            q.isEmpty ||
            $0.title.localizedCaseInsensitiveContains(q) ||
            ($0.turn.question?.localizedCaseInsensitiveContains(q) ?? false) ||
            $0.projectName.localizedCaseInsensitiveContains(q) ||
            $0.vendor.rawValue.localizedCaseInsensitiveContains(q)
        }
    }

    private enum AgentChatItem: Identifiable {
        case live(AgentProcess)
        case local(DetectedLocalSession)

        var id: String {
            switch self {
            case .live(let p): return "live-\(p.id)"
            case .local(let s): return "local-\(s.id)"
            }
        }
    }

    private func combinedChatItems(for vendor: AgentVendor) -> [AgentChatItem] {
        let liveList = filteredProcesses.filter { $0.vendor == vendor }
        let localList = filteredLocalSessions.filter { $0.vendor == vendor }
        return liveList.map { .live($0) } + localList.map { .local($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Top controls
                HStack(spacing: 12) {
                    Picker("보기 방식", selection: $viewMode) {
                        Text("앱별 그룹").tag(0)
                        Text("전체 리스트").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)

                    Spacer()
                    Toggle("브라우저 탭", isOn: $monitor.scanBrowserTabs)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .onChange(of: monitor.scanBrowserTabs) { _, _ in monitor.refreshBrowserTabs() }
                    Button("스캔") { monitor.refresh() }.controlSize(.small)
                }

                if let hint = monitor.browserAutomationHint {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(hint).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("자동화 설정 열기") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.3), lineWidth: 1))
                }

                if let hint = monitor.geminiPreviewHint {
                    Label(hint, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Live Processes + Per-Vendor Recent Local Chat Logs
                let allVendorsSet = Set(filteredProcesses.map(\.vendor)).union(Set(filteredLocalSessions.map(\.vendor)))
                if allVendorsSet.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("실행 중인 AI 프로세스나 최근 채팅 기록이 없습니다.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .interactiveCard(cornerRadius: 16)
                } else if viewMode == 0 {
                    // 최신 실행·활동 순으로 에이전트 정렬
                    let vendors: [AgentVendor] = Array(allVendorsSet).sorted { lhs, rhs in
                        let lGroup = filteredProcesses.filter { $0.vendor == lhs }
                        let rGroup = filteredProcesses.filter { $0.vendor == rhs }
                        let lLatest = max(
                            lGroup.map(\.lastActiveAt).max() ?? .distantPast,
                            filteredLocalSessions.filter { $0.vendor == lhs }.map(\.modifiedAt).max() ?? .distantPast
                        )
                        let rLatest = max(
                            rGroup.map(\.lastActiveAt).max() ?? .distantPast,
                            filteredLocalSessions.filter { $0.vendor == rhs }.map(\.modifiedAt).max() ?? .distantPast
                        )
                        if abs(lLatest.timeIntervalSince(rLatest)) > 1.0 {
                            return lLatest > rLatest
                        }
                        return lhs.rawValue < rhs.rawValue
                    }
                    VStack(spacing: 12) {
                        ForEach(vendors, id: \.self) { vendor in
                            let items = combinedChatItems(for: vendor)
                            let liveCount = filteredProcesses.filter { $0.vendor == vendor }.count
                            let isExpanded = !collapsedVendors.contains(vendor)
                            let isShowingAll = expandedLimitVendors.contains(vendor)
                            let visibleItems = isShowingAll ? items : Array(items.prefix(3))
                            let hiddenCount = max(0, items.count - 3)

                            VStack(alignment: .leading, spacing: 10) {
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        if collapsedVendors.contains(vendor) {
                                            collapsedVendors.remove(vendor)
                                        } else {
                                            collapsedVendors.insert(vendor)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        VendorIconView(vendor: vendor, size: 26)
                                        Text(vendor.rawValue).font(.headline)
                                        Text("\(items.count)개").font(.caption).foregroundStyle(.secondary)
                                        if liveCount > 0 {
                                            Text("실시간 \(liveCount)")
                                                .font(.system(size: 10, weight: .semibold))
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.green.opacity(0.14), in: Capsule())
                                                .foregroundStyle(.green)
                                        }
                                        Spacer()
                                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                            .font(.caption.bold())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)

                                if isExpanded {
                                    VStack(spacing: 8) {
                                        ForEach(visibleItems) { entry in
                                            switch entry {
                                            case .live(let proc):
                                                processRow(proc)
                                            case .local(let item):
                                                localSessionRow(item)
                                            }
                                        }
                                    }

                                    if hiddenCount > 0 {
                                        Button {
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                                if isShowingAll {
                                                    expandedLimitVendors.remove(vendor)
                                                } else {
                                                    expandedLimitVendors.insert(vendor)
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Text(isShowingAll ? "접기 (상위 3개만 보기)" : "+ \(hiddenCount)개 더보기")
                                                    .font(.caption.weight(.semibold))
                                                Image(systemName: isShowingAll ? "chevron.up" : "chevron.down")
                                                    .font(.caption2)
                                            }
                                            .foregroundStyle(vendor.accentColor)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .background(vendor.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(14)
                            .interactiveCard(cornerRadius: 15, accent: vendor.accentColor)
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(filteredProcesses.enumerated()), id: \.element.id) { idx, proc in
                            processRow(proc).staggerAppear(idx)
                        }
                        ForEach(filteredLocalSessions) { item in
                            localSessionRow(item)
                        }
                    }
                }

                // Manual Session Handoff Notes
                VStack(alignment: .leading, spacing: 12) {
                    Text("채팅 세션 핸드오프 메모").font(.headline)
                    HStack(spacing: 8) {
                        Picker("", selection: $newVendor) {
                            ForEach([AgentVendor.gemini, .codex, .claude, .chatgpt], id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 105)
                        TextField("진행 중인 작업 제목", text: $newTitle).textFieldStyle(.roundedBorder)
                        TextField("다음 지시 메모", text: $newNextStep).textFieldStyle(.roundedBorder)
                        Button("추가") {
                            guard !newTitle.isEmpty else { return }
                            store.addSession(ChatSession(
                                title: newTitle,
                                vendor: newVendor,
                                sourceLabel: "\(newVendor.rawValue) 세션",
                                status: .running,
                                workspacePath: "",
                                linkURL: "",
                                notes: "",
                                nextStep: newNextStep
                            ))
                            newTitle = ""; newNextStep = ""
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !store.sessions.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(store.sessions) { s in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("[\(s.vendor.rawValue)] \(s.title)").font(.subheadline.bold())
                                        Text("경과 \(s.elapsedSeconds / 60)분 \(s.elapsedSeconds % 60)초\(s.nextStep.isEmpty ? "" : " · 다음: \(s.nextStep)")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("복사") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString("[\(s.vendor.rawValue)] \(s.title)\n다음 지시: \(s.nextStep)", forType: .string)
                                    }
                                    .controlSize(.small)
                                    Button(role: .destructive) { store.deleteSession(s) } label: {
                                        Image(systemName: "trash")
                                    }
                                    .controlSize(.small)
                                }
                                .padding(12)
                                .interactiveCard(cornerRadius: 12, accent: s.vendor.accentColor)
                            }
                        }
                    }
                }
            }
            .padding(26)
        }
        .sheet(item: $geminiChat) { GeminiTranscriptSheet(source: $0) }
    }

    private func localSessionRow(_ item: DetectedLocalSession) -> some View {
        LocalSessionRow(
            item: item,
            onSelect: { monitor.openRecording(item) },
            onResumeCLI: { AgentOrchestrator.resumeLocalSession(item) },
            onRead: item.vendor == .gemini ? { geminiChat = .local(item) } : nil,
            onOpenFolder: { AppLauncher.openInFinder(item.path) }
        )
    }

    private func processRow(_ proc: AgentProcess) -> some View {
        ChatProcessRow(
            proc: proc,
            onSelect: { monitor.focusProcess(proc) },
            onOpenRecording: proc.recentChatTitle.flatMap { _ in
                proc.linkedSession.map { session in { monitor.openRecording(session) } }
            },
            onSaveMemo: {
                store.addSession(ChatSession(
                    title: proc.displayTitle,
                    vendor: proc.vendor,
                    sourceLabel: proc.sourceBadge,
                    status: .running,
                    workspacePath: proc.workingDirectory ?? "",
                    linkURL: proc.tabURL ?? "",
                    notes: ""
                ))
            },
            onTerminate: proc.sourceKind != .browserTab && proc.vendor != .orca ? { monitor.terminateProcess(proc) } : nil
        )
    }
}

private struct ChatProcessRow: View {
    let proc: AgentProcess
    let onSelect: () -> Void
    let onOpenRecording: (() -> Void)?
    let onSaveMemo: () -> Void
    let onTerminate: (() -> Void)?

    @State private var isHovering = false
    @State private var launchFlash = false

    private func triggerSelect() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.56)) {
            launchFlash = true
        }
        onSelect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.easeOut(duration: 0.2)) {
                launchFlash = false
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            controls
            ChatPreviewLines(proc: proc, openRecording: onOpenRecording)
                .padding(.leading, proc.chatTurn.isEmpty ? 0 : 44)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(launchFlash ? proc.vendor.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.92 : 0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    launchFlash ? proc.vendor.accentColor : (isHovering ? proc.vendor.accentColor.opacity(0.55) : Color.primary.opacity(0.08)),
                    lineWidth: launchFlash ? 2 : 1
                )
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovering = hovering }
        }
        .contextMenu {
            Button("이 채팅으로 이동") { triggerSelect() }
            Button("핸드오프 메모 저장") { onSaveMemo() }
            if let onTerminate {
                Divider()
                Button("프로세스 종료", role: .destructive) { onTerminate() }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: triggerSelect) {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        VendorIconView(vendor: proc.vendor, size: 32)
                            .scaleEffect(launchFlash ? 1.1 : (isHovering ? 1.04 : 1.0))
                            .animation(.spring(response: 0.22, dampingFraction: 0.58), value: launchFlash)
                            .animation(.easeOut(duration: 0.14), value: isHovering)
                        PulseStatusDot(color: proc.activityState.color, active: proc.activityState.isLiveWork)
                            .offset(x: 4, y: 4)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(proc.displayTitle)
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(proc.activityLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(proc.activityState.color.opacity(0.16), in: Capsule())
                                .foregroundStyle(proc.activityState.color)
                        }
                        HStack(spacing: 6) {
                            Text(proc.sourceBadge)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(proc.vendor.accentColor.opacity(0.12), in: Capsule())
                                .foregroundStyle(proc.vendor.accentColor)
                            if let proj = proc.projectName, !proj.isEmpty {
                                Text("📁 \(proj)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if let branch = proc.gitBranch, !branch.isEmpty {
                                Text("⎇ \(branch)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            if proc.chatTopic != nil && proc.displayTitle != proc.name {
                                Text(proc.name)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer()
                    if proc.sourceKind != .browserTab {
                        Text(String(format: "CPU %.1f%%", proc.cpuPercent))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 3) {
                        Text("이동")
                            .font(.caption2.weight(.semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(proc.vendor.accentColor)
                    .opacity(isHovering || launchFlash ? 1.0 : 0.72)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(AppTileButtonStyle(pressedScale: 0.985, pressOffsetY: 1.0))
            .help(proc.focusActionTooltip)

            if isHovering {
                HStack(spacing: 4) {
                    Button(action: onSaveMemo) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .help("현재 채팅 세션을 핸드오프 메모로 저장")

                    if let onTerminate {
                        Button(action: onTerminate) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.red)
                                .frame(width: 24, height: 24)
                                .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .help("이 프로세스 종료")
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

private struct LocalSessionRow: View {
    let item: DetectedLocalSession
    let onSelect: () -> Void
    let onResumeCLI: () -> Void
    let onRead: (() -> Void)?
    let onOpenFolder: () -> Void

    @State private var isHovering = false
    @State private var launchFlash = false

    private func triggerSelect() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.56)) {
            launchFlash = true
        }
        onSelect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.easeOut(duration: 0.2)) {
                launchFlash = false
            }
        }
    }

    private var primaryActionLabel: String {
        if item.vendor == .gemini || (item.vendor == .claude && !item.isDesktopRecording) { return "CLI에서 재개" }
        return "대화로 이동"
    }

    private var primaryActionHelp: String {
        if item.vendor == .gemini || (item.vendor == .claude && !item.isDesktopRecording) {
            return "저장된 대화 ID를 사용해 CLI에서 이어서 엽니다."
        }
        if item.vendor == .codex && !(item.sessionId ?? "").isEmpty {
            return "클릭하여 Codex 데스크톱 앱에서 해당 스레드를 바로 엽니다."
        }
        return "Claude Code 데스크톱에서 저장된 대화 ID로 바로 엽니다."
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: triggerSelect) {
                HStack(spacing: 10) {
                    VendorIconView(vendor: item.vendor, size: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Text(item.vendor.rawValue)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(item.vendor.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(item.vendor.accentColor)
                            Text("📁 \(item.projectName)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("·")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(item.modifiedAt, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        Text(primaryActionLabel)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(item.vendor.accentColor)
                    .opacity(isHovering || launchFlash ? 1.0 : 0.78)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(AppTileButtonStyle(pressedScale: 0.985, pressOffsetY: 1.0))
            .help(primaryActionHelp)

            Button(action: onResumeCLI) {
                HStack(spacing: 3) {
                    Image(systemName: "terminal")
                        .font(.system(size: 9, weight: .semibold))
                    Text("CLI")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
            .disabled(!item.canResumeCLI)
            .help(item.canResumeCLI ? "터미널 CLI에서 이 세션을 바로 이어서 열기" : "프로젝트 폴더와 세션 ID를 확인할 수 없습니다.")

            if isHovering {
                Button(action: onOpenFolder) {
                    Image(systemName: "folder")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .help("세션 폴더 열기")
                .transition(.opacity)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(launchFlash ? item.vendor.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.92 : 0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    launchFlash ? item.vendor.accentColor : (isHovering ? item.vendor.accentColor.opacity(0.55) : Color.primary.opacity(0.08)),
                    lineWidth: launchFlash ? 2 : 1
                )
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovering = hovering }
        }
        .contextMenu {
            if let onRead { Button("저장된 질문과 답변 보기", action: onRead) }
            Button("데스크톱 앱으로 열기") { triggerSelect() }
            Button("터미널(CLI)로 이어하기") { onResumeCLI() }
            Divider()
            Button("세션 폴더 열기") { onOpenFolder() }
        }
    }
}

// MARK: - 3. Shared App Tiles (Used by Home & Unified Apps/Shortcuts Screen)

private struct HomeAppTile: View {
    let app: ManagedApp
    let isRunning: Bool
    let onLaunch: () -> Void
    @State private var isHovering = false
    @State private var launchFlash = false

    private func triggerLaunch() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
            launchFlash = true
        }
        onLaunch()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.easeOut(duration: 0.2)) {
                launchFlash = false
            }
        }
    }

    var body: some View {
        Button(action: triggerLaunch) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    NativeAppIconView(app: app, size: 38)
                        .scaleEffect(launchFlash ? 1.12 : (isHovering ? 1.05 : 1.0))
                        .animation(.spring(response: 0.24, dampingFraction: 0.58), value: launchFlash)
                        .animation(.easeOut(duration: 0.14), value: isHovering)
                    Spacer()
                    if let s = app.shortcutIndex { KbdBadge(text: "⌘\(s)") }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(isRunning ? .green : .gray.opacity(0.45)).frame(width: 6, height: 6)
                        Text(isRunning ? "실행 중" : app.launchKind.rawValue)
                            .font(.caption2)
                            .foregroundStyle(isRunning ? .green : .secondary)
                    }
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(launchFlash ? app.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.92 : 0.76))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        launchFlash ? app.accentColor : (isHovering ? app.accentColor.opacity(0.5) : Color.primary.opacity(0.08)),
                        lineWidth: launchFlash ? 2 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(AppTileButtonStyle())
        .onHover { isHovering = $0 }
    }
}

private struct HomeCliTile: View {
    let app: ManagedApp
    let isRunning: Bool
    let onLaunch: () -> Void
    @State private var isHovering = false
    @State private var launchFlash = false

    private func triggerLaunch() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
            launchFlash = true
        }
        onLaunch()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.easeOut(duration: 0.2)) {
                launchFlash = false
            }
        }
    }

    var body: some View {
        Button(action: triggerLaunch) {
            HStack(spacing: 12) {
                NativeAppIconView(app: app, size: 36)
                    .scaleEffect(launchFlash ? 1.12 : (isHovering ? 1.05 : 1.0))
                    .animation(.spring(response: 0.24, dampingFraction: 0.58), value: launchFlash)
                    .animation(.easeOut(duration: 0.14), value: isHovering)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                    Text("$ \(app.target)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                PulseStatusDot(color: isRunning ? .green : .gray.opacity(0.4), active: isRunning)
                if let s = app.shortcutIndex { KbdBadge(text: "⌘\(s)") }
            }
            .padding(13)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(launchFlash ? app.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.92 : 0.76))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        launchFlash ? app.accentColor : (isHovering ? app.accentColor.opacity(0.5) : Color.primary.opacity(0.08)),
                        lineWidth: launchFlash ? 2 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(AppTileButtonStyle())
        .onHover { isHovering = $0 }
    }
}

struct AppListTile: View {
    let app: ManagedApp
    let isRunning: Bool
    let onLaunch: () -> Void
    let onQuit: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false
    @State private var launchFlash = false

    private func triggerLaunch() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
            launchFlash = true
        }
        onLaunch()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            withAnimation(.easeOut(duration: 0.2)) {
                launchFlash = false
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: triggerLaunch) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        NativeAppIconView(app: app, size: 38)
                            .scaleEffect(launchFlash ? 1.12 : (isHovering ? 1.05 : 1.0))
                            .animation(.spring(response: 0.24, dampingFraction: 0.58), value: launchFlash)
                            .animation(.easeOut(duration: 0.14), value: isHovering)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                            Text(app.launchKind == .cliCommand ? "$ \(app.target)" : app.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let idx = app.shortcutIndex { KbdBadge(text: "⌘\(idx)") }
                    }
                    HStack(spacing: 6) {
                        Circle().fill(isRunning ? Color.green : Color.gray.opacity(0.4)).frame(width: 6, height: 6)
                        Text(isRunning ? "실행 중 · 클릭하여 이동" : (app.launchKind == .cliCommand ? "클릭하여 터미널 실행" : "클릭하여 실행"))
                            .font(.caption2)
                            .foregroundStyle(isRunning ? .green : .secondary)
                        Spacer()
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(launchFlash ? app.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.92 : 0.76))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            launchFlash ? app.accentColor : (isHovering ? app.accentColor.opacity(0.55) : Color.primary.opacity(0.08)),
                            lineWidth: launchFlash ? 2 : 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(AppTileButtonStyle())
            .help(isRunning ? "클릭하여 \(app.name) 창으로 이동합니다." : "클릭하여 \(app.name)을(를) 실행합니다.")

            if isHovering {
                HStack(spacing: 4) {
                    if isRunning && app.launchKind == .macApp {
                        Button(action: onQuit) {
                            Image(systemName: "power")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.orange)
                                .frame(width: 24, height: 24)
                                .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .help("\(app.name) 종료")
                    }
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.red)
                            .frame(width: 24, height: 24)
                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .help("앱 목록에서 삭제")
                }
                .padding(10)
                .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            Button(isRunning ? "이동" : "실행") { triggerLaunch() }
            if isRunning && app.launchKind == .macApp {
                Button("앱 종료") { onQuit() }
            }
            Divider()
            Button("목록에서 삭제", role: .destructive) { onDelete() }
        }
    }
}

// MARK: - 4. 3.5" Mini Monitor Launch Screen

struct MiniMonitorLaunchScreen: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    let openMini: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    Button("3.5\" 전용 창 열기 (⌘M)", action: openMini)
                        .buttonStyle(.borderedProminent)
                    Button("전체 화면으로 열기") {
                        AppLauncher.openHUDInFullScreen(openMini)
                    }
                    .buttonStyle(.bordered)
                    Button("보조 3.5인치 모니터로 스냅") {
                        openMini()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            AppLauncher.snapMiniWindowToSecondaryScreen()
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .staggerAppear(0)

                MiniMonitorView(isPreview: true, onOpenDedicatedWindow: openMini)
                    .environmentObject(store)
                    .environmentObject(monitor)
                    .frame(width: 720, height: 405)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .padding(10)
                    .background(Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
                    .staggerAppear(1)
            }
            .frame(maxWidth: .infinity)
            .padding(26)
        }
    }
}

// MARK: - Sheets (Prompt Hub, Quick Add, Command Palette)

struct PromptHubSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: DataStore
    @State private var title = ""
    @State private var bodyText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("프롬프트 허브", systemImage: "sparkles").font(.headline)
                Spacer()
                Button("닫기") { dismiss() }
            }
            HStack {
                TextField("제목", text: $title).textFieldStyle(.roundedBorder).frame(width: 140)
                TextField("자주 쓰는 프롬프트 내용", text: $bodyText).textFieldStyle(.roundedBorder)
                Button("저장") {
                    guard !title.isEmpty && !bodyText.isEmpty else { return }
                    store.addPrompt(PromptSnippet(title: title, tag: "일반", body: bodyText))
                    title = ""; bodyText = ""
                }
                .buttonStyle(.borderedProminent)
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(store.prompts) { pr in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(pr.title).font(.subheadline.bold())
                                Spacer()
                                Button("복사") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(pr.body, forType: .string)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                Button(role: .destructive) { store.deletePrompt(pr) } label: {
                                    Image(systemName: "trash")
                                }
                                .controlSize(.small)
                            }
                            Text(pr.body).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .interactiveCard(cornerRadius: 12)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
    }
}

struct QuickAddAppSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    @State private var name = ""
    @State private var target = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("간편 앱 추가").font(.headline)
                Spacer()
                Button("닫기") { dismiss() }
            }
            Button {
                if let picked = AppLauncher.pickLocalApp() {
                    store.quickAddMacApp(name: picked.name, path: picked.path, bundleId: picked.bundleId)
                    dismiss()
                }
            } label: {
                Label("Finder에서 .app 선택 (또는 앱 화면에 드래그 앤 드롭)", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity)
                    .padding(10)
            }
            .buttonStyle(.bordered)

            Text("현재 이 Mac에서 실행 중인 앱 원클릭 추가").font(.caption.bold()).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(monitor.runningMacAppsSnapshot, id: \.path) { item in
                        HStack {
                            Text(item.name).font(.subheadline)
                            Spacer()
                            Button("추가") {
                                store.quickAddMacApp(name: item.name, path: item.path, bundleId: item.bundleId)
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .frame(height: 150)

            Divider()
            Text("웹 URL 또는 CLI 1줄 등록").font(.caption.bold()).foregroundStyle(.secondary)
            HStack {
                TextField("이름", text: $name).textFieldStyle(.roundedBorder)
                TextField("https://... 또는 cli 명령어", text: $target).textFieldStyle(.roundedBorder)
                Button("추가") {
                    guard !name.isEmpty && !target.isEmpty else { return }
                    store.quickAddTarget(name: name, target: target)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

struct CommandPaletteSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    let openMini: () -> Void
    @State private var query = ""

    var body: some View {
        VStack(spacing: 10) {
            TextField("앱 전환, CLI 실행, AI 프로세스, 3.5\" 모니터...", text: $query)
                .textFieldStyle(.roundedBorder)
            List {
                Button("3.5인치 미니 모니터 열기 (⌘M)") { openMini(); dismiss() }
                ForEach(monitor.sortAppsByPriority(store.apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) })) { app in
                    Button("\(app.name) \(app.launchKind == .cliCommand ? "터미널 실행" : "앱으로 이동")") {
                        store.recordLaunch(app); dismiss()
                    }
                }
                ForEach(monitor.agentProcesses.filter {
                    query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.sourceBadge.localizedCaseInsensitiveContains(query)
                }) { proc in
                    Button("[\(proc.vendor.rawValue)] \(proc.sourceBadge) 포커스") {
                        monitor.focusProcess(proc); dismiss()
                    }
                }
            }
            .frame(height: 260)
        }
        .padding(16)
        .frame(width: 460)
    }
}
