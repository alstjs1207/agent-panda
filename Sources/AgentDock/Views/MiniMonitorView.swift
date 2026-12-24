import AppKit
import SwiftUI

enum MiniHUDMode: String, CaseIterable, Identifiable {
    case overview = "상태"
    case usage = "사용량"
    case focus = "포커스"
    var id: String { rawValue }
}

private struct HUDWindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            if let win = view?.window { onResolve(win) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { [weak nsView] in
            if let win = nsView?.window { onResolve(win) }
        }
    }
}

struct MiniMonitorView: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor

    var isPreview: Bool = false
    var onOpenDedicatedWindow: (() -> Void)? = nil

    @State private var isPortrait = false
    @State private var hudMode: MiniHUDMode = .overview
    @State private var selectedVendor: AgentVendor? = nil
    @State private var focusedProcessID: String?
    @State private var brightness: Double = 1.0 // 1.0, 0.76, 0.56
    @State private var isPinnedOnTop = false
    @State private var isFullScreen = false
    @State private var hostWindow: NSWindow? = nil

    @State private var displayedVendorOrder: [AgentVendor] = []
    private var usageOrderedVendors: [AgentVendor] { [.claude, .codex, .gemini] }

    private var groupedVendors: [HUDVendorGroup] {
        HUDVendorSelection.select(processes: monitor.hudSessionProcesses,
                                  previousOrder: displayedVendorOrder, now: monitor.lastUpdated)
    }

    private var activeSessionCount: Int {
        Set(monitor.hudSessionProcesses.filter { $0.activityState.isLiveWork }
            .map { $0.activitySessionKey ?? $0.id }).count
    }

    private var waitingProcs: [AgentProcess] {
        monitor.hudSessionProcesses.filter { $0.activityState == .waiting }
    }

    private func targetHUDWindow() -> NSWindow? {
        guard !isPreview else { return nil }
        return hostWindow ?? AppLauncher.findHUDWindow()
    }

    /// 네이티브 macOS 전체 화면(.fullScreenPrimary)을 허용하고, 전체 화면 진입 시 항상 위 고정(.floating)을 자동 해제
    private func applyWindowLevel(_ floating: Bool) {
        guard let win = targetHUDWindow() else { return }
        isFullScreen = win.styleMask.contains(.fullScreen)
        if isFullScreen { isPinnedOnTop = false }
        AppLauncher.configureHUDWindow(win, floating: floating && !isFullScreen)
    }

    private func toggleNativeFullScreen() {
        if isPreview {
            guard let onOpenDedicatedWindow else { return }
            AppLauncher.openHUDInFullScreen(onOpenDedicatedWindow)
            return
        }
        guard let win = targetHUDWindow() else { return }
        isPinnedOnTop = false
        AppLauncher.toggleHUDFullScreen(win)
    }

    private func fullScreenButton(scale: CGFloat) -> some View {
        Button(action: toggleNativeFullScreen) {
            Label(isFullScreen ? "종료" : "전체 화면", systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 14 * scale, weight: .bold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isFullScreen ? Color(hex: "4ADE80") ?? .green : Color.white.opacity(0.9))
                .padding(.horizontal, 12 * scale)
                .frame(height: 34 * scale)
                .background(Color.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("f", modifiers: [.control, .command])
        .help(isFullScreen ? "전체 화면 종료 (⌃⌘F)" : "전체 화면 전환 (⌃⌘F)")
    }

    private func cycleBrightness() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if brightness > 0.9 { brightness = 0.76 }
            else if brightness > 0.65 { brightness = 0.56 }
            else { brightness = 1.0 }
        }
    }

    var body: some View {
        GeometryReader { geo in
            // 960×540 (가로) / 540×960 (세로) 기준 고대비 반응형 스케일
            let baseW: CGFloat = isPortrait ? 540 : 960
            let baseH: CGFloat = isPortrait ? 960 : 540
            let scale = max(0.38, min(1.35, min(geo.size.width / baseW, geo.size.height / baseH)))

            VStack(spacing: 14 * scale) {
                // 1. Top HUD Header & Mode Switcher
                HStack(spacing: 12 * scale) {
                    if let v = selectedVendor {
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                selectedVendor = nil
                            }
                        } label: {
                            HStack(spacing: 5 * scale) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 16 * scale, weight: .heavy))
                                Text("전체")
                                    .font(.system(size: 17 * scale, weight: .bold))
                            }
                            .padding(.horizontal, 14 * scale)
                            .padding(.vertical, 7 * scale)
                            .background(Color.white.opacity(0.18), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Text(v.rawValue)
                            .font(.system(size: 24 * scale, weight: .heavy))
                            .foregroundStyle(v.accentColor)
                    } else {
                        PulseStatusDot(
                            color: !waitingProcs.isEmpty ? .orange : (activeSessionCount == 0 ? .gray : .green),
                            active: activeSessionCount > 0
                        )
                        .scaleEffect(1.45 * scale)
                        .frame(width: 24 * scale, height: 24 * scale)

                        Text("3.5\" HUD")
                            .font(.system(size: 24 * scale, weight: .heavy))
                            .foregroundStyle(.white)

                        if activeSessionCount > 0 {
                            Text("\(activeSessionCount) WORK")
                                .font(.system(size: 13 * scale, weight: .heavy, design: .monospaced))
                                .padding(.horizontal, 10 * scale)
                                .padding(.vertical, 4 * scale)
                                .background(Color.green.opacity(0.24), in: Capsule())
                                .foregroundStyle(Color(hex: "4ADE80") ?? .green)
                        }
                    }

                    Spacer(minLength: 8 * scale)

                    // 3-Mode High-Contrast Pill Switcher
                    if selectedVendor == nil {
                        HStack(spacing: 4 * scale) {
                            ForEach(MiniHUDMode.allCases) { mode in
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        hudMode = mode
                                    }
                                    if mode == .usage { monitor.refreshQuotaUsage(force: false) }
                                } label: {
                                    Text(mode.rawValue)
                                        .font(.system(size: 16 * scale, weight: .heavy))
                                        .padding(.horizontal, 16 * scale)
                                        .padding(.vertical, 7 * scale)
                                        .background(hudMode == mode ? Color.white : Color.clear, in: Capsule())
                                        .foregroundStyle(hudMode == mode ? Color.black : Color.white.opacity(0.68))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4 * scale)
                        .background(Color.white.opacity(0.12), in: Capsule())
                    }

                    // Hardware Quick Controls
                    HStack(spacing: 8 * scale) {
                        Button(action: cycleBrightness) {
                            Image(systemName: brightness < 0.9 ? "sun.min.fill" : "sun.max.fill")
                                .font(.system(size: 18 * scale, weight: .semibold))
                                .foregroundStyle(brightness < 0.9 ? Color.yellow : Color.white.opacity(0.75))
                                .frame(width: 34 * scale, height: 34 * scale)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("야간 밝기 조절 (\(Int(brightness * 100))%)")

                        Button {
                            guard !isFullScreen else { return }
                            isPinnedOnTop.toggle()
                            applyWindowLevel(isPinnedOnTop)
                        } label: {
                            Image(systemName: isPinnedOnTop ? "pin.fill" : "pin")
                                .font(.system(size: 17 * scale, weight: .semibold))
                                .foregroundStyle(isPinnedOnTop ? Color(hex: "818CF8") ?? .indigo : Color.white.opacity(0.6))
                                .frame(width: 34 * scale, height: 34 * scale)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isFullScreen ? "전체 화면에서는 고정 비활성" : "항상 위 고정 (전체 화면 진입 시 자동 해제)")

                        fullScreenButton(scale: scale)

                        Button {
                            AppLauncher.snapMiniWindowToSecondaryScreen()
                        } label: {
                            Image(systemName: "rectangle.on.rectangle")
                                .font(.system(size: 17 * scale, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 34 * scale, height: 34 * scale)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("보조 3.5인치 모니터로 스냅")

                        Button {
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                                isPortrait.toggle()
                            }
                        } label: {
                            Image(systemName: "rotate.right")
                                .font(.system(size: 17 * scale, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 34 * scale, height: 34 * scale)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("가로/세로 전환")
                    }
                }
                .foregroundStyle(.white)

                // 2. Priority Waiting Alert Banner (High-Contrast Vivid Orange)
                if let firstWaiting = waitingProcs.first, selectedVendor == nil {
                    Button { monitor.focusProcess(firstWaiting) } label: {
                        HStack(spacing: 12 * scale) {
                            PulseStatusDot(color: .orange, active: true)
                                .scaleEffect(1.35 * scale)
                            Text("응답 대기 \(waitingProcs.count)건 · \(firstWaiting.vendor.rawValue) · \(firstWaiting.displayTitle)")
                                .font(.system(size: 18 * scale, weight: .heavy))
                                .foregroundStyle(Color(hex: "FDBA74") ?? .orange)
                                .lineLimit(1)
                            Spacer()
                            Text("이동 ↗")
                                .font(.system(size: 15 * scale, weight: .heavy))
                                .padding(.horizontal, 14 * scale)
                                .padding(.vertical, 6 * scale)
                                .background(Color.orange, in: Capsule())
                                .foregroundStyle(.black)
                        }
                        .padding(.horizontal, 16 * scale)
                        .padding(.vertical, 10 * scale)
                        .background(
                            LinearGradient(
                                colors: [Color.orange.opacity(0.32), Color.orange.opacity(0.16)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: RoundedRectangle(cornerRadius: 16 * scale, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16 * scale, style: .continuous)
                                .strokeBorder(Color.orange.opacity(0.9), lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // 3. Main HUD Content Area (Fills full height with vivid contrast)
                Group {
                    if let v = selectedVendor {
                        vendorDrilldownView(v, scale: scale)
                    } else {
                        switch hudMode {
                        case .overview: overviewGridView(scale: scale)
                        case .usage: usageHudView(scale: scale)
                        case .focus: focusHudView(scale: scale)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let error = monitor.navigationError {
                    HStack(spacing: 8 * scale) {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 13 * scale, weight: .semibold))
                            .lineLimit(3)
                        Spacer()
                        Button("닫기") { monitor.navigationError = nil }.buttonStyle(.plain)
                    }
                    .foregroundStyle(.white)
                    .padding(6 * scale)
                    .background(.orange.opacity(0.30), in: RoundedRectangle(cornerRadius: 6 * scale))
                }

                // 4. Bottom Telemetry & Bold Desk Clock Footer
                HStack(spacing: 12 * scale) {
                    Button {
                        monitor.refresh()
                        monitor.refreshQuotaUsage(force: true)
                    } label: {
                        HStack(spacing: 8 * scale) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 17 * scale, weight: .bold))
                                .foregroundStyle(Color(hex: "818CF8") ?? .indigo)
                            Text("작업 \(activeSessionCount) · 로그 \(monitor.detectedLocalSessions.count)")
                                .font(.system(size: 18 * scale, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text(monitor.lastUpdated, style: .time)
                        .font(.system(size: 26 * scale, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .padding(.top, 8 * scale)
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1)
                }
            }
            .padding(20 * scale)
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay {
                if !isPreview, let proposal = monitor.presentedCompanionProposal {
                    CompanionQuestionView(
                        proposal: proposal, size: geo.size,
                        onApprove: { monitor.approveCompanionProposal(id: proposal.id) },
                        onLater: { monitor.deferCompanionProposal(id: proposal.id) },
                        onDismiss: { monitor.dismissCompanionProposal(id: proposal.id) }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .task(id: proposal.id) {
                        try? await Task.sleep(nanoseconds: 20_000_000_000)
                        guard !Task.isCancelled else { return }
                        monitor.deferCompanionProposal(id: proposal.id)
                    }
                }
            }
        }
        .background(Color.black)
        .opacity(brightness)
        .background(Color.black)
        .frame(
            minWidth: isPreview ? nil : (isPortrait ? 240 : 320),
            idealWidth: isPreview ? nil : (isPortrait ? 540 : 960),
            maxWidth: .infinity,
            minHeight: isPreview ? nil : (isPortrait ? 320 : 200),
            idealHeight: isPreview ? nil : (isPortrait ? 960 : 540),
            maxHeight: .infinity
        )
        .background {
            if !isPreview {
                HUDWindowAccessor { win in
                    if hostWindow !== win {
                        hostWindow = win
                        applyWindowLevel(isPinnedOnTop)
                    }
                    AppLauncher.fulfillHUDFullScreenRequest(for: win)
                }
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: isPortrait)
        .animation(.easeInOut(duration: 0.24), value: monitor.presentedCompanionProposal?.id)
        .animation(.easeInOut(duration: 0.3), value: groupedVendors.map(\.vendor))
        .onChange(of: groupedVendors.map(\.vendor), initial: true) { _, vendors in
            displayedVendorOrder = vendors
        }
        .onAppear {
            if !isPreview {
                applyWindowLevel(isPinnedOnTop)
                monitor.setCompanionHUDVisible(true)
            }
            monitor.refreshQuotaUsage(force: false)
        }
        .onDisappear {
            if !isPreview { monitor.setCompanionHUDVisible(false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if let win = note.object as? NSWindow, win === targetHUDWindow() {
                monitor.setCompanionHUDVisible(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { note in
            if let win = note.object as? NSWindow, win === targetHUDWindow() {
                monitor.setCompanionHUDVisible(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { note in
            if let win = note.object as? NSWindow, win === targetHUDWindow() {
                monitor.setCompanionHUDVisible(true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { note in
            if let win = note.object as? NSWindow, win === targetHUDWindow() {
                isFullScreen = true
                isPinnedOnTop = false
                win.level = .normal
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            if let win = note.object as? NSWindow, win === targetHUDWindow() {
                isFullScreen = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            if let win = note.object as? NSWindow, win === targetHUDWindow() {
                isFullScreen = false
                applyWindowLevel(isPinnedOnTop)
            }
        }
    }

    // MARK: - Mode 1: Three Stacked Vendor Rows

    @ViewBuilder
    private func overviewGridView(scale: CGFloat) -> some View {
        VStack(spacing: 12 * scale) {
            if groupedVendors.isEmpty {
                VStack(spacing: 12 * scale) {
                    Image(systemName: "checkmark.circle").font(.system(size: 40 * scale))
                    Text("진행 중인 에이전트가 없습니다").font(.system(size: 25 * scale, weight: .heavy))
                    Text("새 작업을 시작하면 자동으로 표시됩니다.").font(.system(size: 17 * scale))
                }
                .foregroundStyle(.white.opacity(0.65))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(groupedVendors, id: \.vendor) { item in
                let isActive = !item.procs.isEmpty
                let latestProcess = item.selected
                let completion = latestProcess.sessionActivity.updatedAt
                let activity = HUDActivityState.resolve(process: latestProcess)
                let quota = monitor.quotaUsage(for: item.vendor)
                let isWaiting = activity == .waiting
                let statusColor = activity.tint(accent: item.vendor.accentColor)
                let statusText = activity.label
                let cardTintColor = activity == .idle ? item.vendor.accentColor : statusColor
                let pct = quota.usedPercent
                let barRatio = quota.isOfficialQuota ? Double(pct) / 100.0 : 0
                let barAccent: Color = pct >= 80 ? .orange : (pct > 0 || isActive ? cardTintColor : Color.white.opacity(0.2))
                let cardLayout = isPortrait
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10 * scale))
                    : AnyLayout(HStackLayout(spacing: 18 * scale))

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        selectedVendor = item.vendor
                    }
                } label: {
                    cardLayout {
                        VStack(alignment: .leading, spacing: 10 * scale) {
                            HStack(spacing: 10 * scale) {
                                VendorIconView(vendor: item.vendor, size: 34 * scale)
                                    .shadow(color: isActive ? item.vendor.accentColor.opacity(0.55) : .clear, radius: 8 * scale)
                                Text(item.vendor.rawValue)
                                    .font(.system(size: 25 * scale, weight: .heavy))
                                    .foregroundStyle(isActive ? .white : .white.opacity(0.58))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }

                            HStack(spacing: 8 * scale) {
                                HStack(spacing: 6 * scale) {
                                    Image(systemName: activity.symbol)
                                        .font(.system(size: 13 * scale, weight: .bold))
                                    Text(statusText)
                                        .font(.system(size: 13 * scale, weight: .heavy))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9 * scale)
                                .padding(.vertical, 5 * scale)
                                .foregroundStyle(isWaiting ? .black : .white.opacity(isActive ? 1 : 0.5))
                                .background(
                                    isWaiting ? Color.orange : statusColor.opacity(isActive ? 0.24 : 0.1),
                                    in: Capsule()
                                )

                                Text(isActive ? "\(item.procs.count) 세션" : "OFF")
                                    .font(.system(size: 13 * scale, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isActive ? item.vendor.accentColor : .white.opacity(0.28))
                                    .lineLimit(1)
                            }
                        }
                        .frame(width: isPortrait ? nil : 180 * scale, alignment: .leading)

                        activeTopicBox(
                            process: latestProcess,
                            isActive: isActive,
                            cardTintColor: cardTintColor,
                            scale: scale
                        )
                        .layoutPriority(1)

                        VStack(alignment: .leading, spacing: 7 * scale) {
                            HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
                                Text(quota.percentLabel)
                                    .font(.system(size: 28 * scale, weight: .black, design: .monospaced))
                                    .foregroundStyle(pct > 0 ? .white : .white.opacity(0.45))
                                Text(quota.shortWindow)
                                    .font(.system(size: 13 * scale, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.65))
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.14))
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [barAccent, barAccent.opacity(0.75)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: geo.size.width * barRatio)
                                }
                            }
                            .frame(height: 8 * scale)

                            Text(quota.shortResetLabel)
                                .font(.system(size: 12 * scale, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                        .frame(width: isPortrait ? nil : 160 * scale, alignment: .leading)
                    }
                    .padding(.horizontal, 18 * scale)
                    .padding(.vertical, 12 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: isWaiting
                                ? [Color.orange.opacity(0.30), Color.orange.opacity(0.10)]
                                : (isActive
                                    ? [item.vendor.accentColor.opacity(0.26), item.vendor.accentColor.opacity(0.08)]
                                    : [Color.white.opacity(0.06), Color.white.opacity(0.03)]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
                    )
                    .overlay {
                        HUDActivityBorder(state: activity, accent: item.vendor.accentColor, scale: scale, completion: completion)
                    }
                    .accessibilityValue(activity.label)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func activeTopicBox(
        process: AgentProcess?,
        isActive: Bool,
        cardTintColor: Color,
        scale: CGFloat
    ) -> some View {
        HStack(spacing: 8 * scale) {
            RoundedRectangle(cornerRadius: 2 * scale)
                .fill(process?.activityState == .working ? .green : cardTintColor)
                .frame(width: 4 * scale, height: 28 * scale)
            Text(process?.displayTitle ?? "열린 세션 없음")
                .font(.system(size: 25 * scale, weight: .heavy))
                .foregroundStyle(.white.opacity(isActive ? 0.93 : 0.35))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 4 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(
            isActive ? Color.black.opacity(0.38) : Color.white.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                .strokeBorder(isActive ? cardTintColor.opacity(0.32) : Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    // MARK: - Mode 2: Provider Quota Usage View (Claude/Codex Weekly, Gemini 5-Hour)

    private func usageHudView(scale: CGFloat) -> some View {
        VStack(spacing: 14 * scale) {
            ForEach(usageOrderedVendors, id: \.self) { vendor in
                usageVendorCard(vendor, scale: scale)
            }
        }
    }

    private func usageVendorCard(_ vendor: AgentVendor, scale: CGFloat) -> some View {
        let quota = monitor.quotaUsage(for: vendor)
        let pct = quota.usedPercent
        let share = pct > 0 ? min(1.0, max(0.05, Double(pct) / 100.0)) : 0.0
        let accent: Color = pct >= 80 ? (Color(hex: "FF9F0A") ?? .orange) : vendor.accentColor
        let weeklyResetSuffix = quota.isStale ? "" : (quota.weeklyResetText.map { " · \($0)" } ?? "")

        return VStack(alignment: .leading, spacing: 12 * scale) {
            HStack(spacing: 14 * scale) {
                VendorIconView(vendor: vendor, size: 42 * scale)
                VStack(alignment: .leading, spacing: 4 * scale) {
                    HStack(spacing: 8 * scale) {
                        Text(vendor.rawValue)
                            .font(.system(size: 25 * scale, weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(quota.windowLabel)
                            .font(.system(size: 13 * scale, weight: .bold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10 * scale)
                            .padding(.vertical, 3 * scale)
                            .background(
                                (quota.isFiveHourWindow ? Color.blue.opacity(0.32) : Color.white.opacity(0.14)),
                                in: Capsule()
                            )
                            .foregroundStyle(quota.isFiveHourWindow ? (Color(hex: "93C5FD") ?? .blue) : .white.opacity(0.85))
                    }
                    Text(quota.statusLabel)
                        .font(.system(size: 15 * scale, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                    if vendor == .gemini {
                        if let percent = quota.weeklyUsedPercent {
                            Text("주간 \(percent)% 사용" + weeklyResetSuffix)
                                .lineLimit(1)
                        } else {
                            Link("Gemini 웹 사용량 확인", destination: GeminiAppUsage.website)
                        }
                    }
                }
                Spacer()
                Text(quota.percentLabel)
                    .font(.system(size: 34 * scale, weight: .black, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(quota.isOfficialQuota && pct > 0 ? accent : .white.opacity(0.45))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    if share > 0 {
                        Capsule().fill(accent)
                            .frame(width: geo.size.width * share)
                    }
                }
            }
            .frame(height: 16 * scale)
        }
        .padding(.horizontal, 20 * scale)
        .padding(.vertical, 16 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: pct > 0
                    ? [accent.opacity(0.24), accent.opacity(0.07)]
                    : [Color.white.opacity(0.06), Color.white.opacity(0.03)],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 20 * scale, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20 * scale, style: .continuous)
                .strokeBorder(pct > 0 ? accent.opacity(0.7) : Color.white.opacity(0.14), lineWidth: 1.8)
        )
    }

    // MARK: - Mode 3: Single-Agent Focus Mode (Giant Telemetry)

    private func focusHudView(scale: CGFloat) -> some View {
        let procs = groupedVendors.map(\.selected)
        return Group {
            if procs.isEmpty {
                VStack(spacing: 12 * scale) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 40 * scale))
                        .foregroundStyle(.gray)
                    Text("실행 중인 AI 에이전트가 없습니다.")
                        .font(.system(size: 24 * scale, weight: .bold))
                        .foregroundStyle(.gray)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let safeIdx = procs.firstIndex { $0.id == focusedProcessID } ?? 0
                let proc = procs[safeIdx]
                let isWaiting = proc.activityState == .waiting
                let statusColor = proc.activityState.color
                let quota = monitor.quotaUsage(for: proc.vendor)

                VStack(alignment: .leading, spacing: 18 * scale) {
                    HStack(spacing: 14 * scale) {
                        VendorIconView(vendor: proc.vendor, size: 58 * scale)
                        VStack(alignment: .leading, spacing: 4 * scale) {
                            Text(proc.vendor.rawValue)
                                .font(.system(size: 32 * scale, weight: .heavy))
                                .foregroundStyle(.white)
                            Text(proc.sourceBadge)
                                .font(.system(size: 18 * scale, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.7))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(proc.activityLabel)
                            .font(.system(size: 18 * scale, weight: .heavy))
                            .padding(.horizontal, 16 * scale)
                            .padding(.vertical, 8 * scale)
                            .background(isWaiting ? Color.orange : statusColor.opacity(0.28), in: Capsule())
                            .foregroundStyle(isWaiting ? .black : .white)
                    }

                    Text(proc.displayTitle)
                        .font(.system(size: 32 * scale, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)


                    HStack(spacing: 24 * scale) {
                        Label("\(quota.shortWindow) \(quota.percentLabel) · \(quota.shortResetLabel)", systemImage: "sparkles")
                        Label(proc.elapsedTime, systemImage: "clock")
                        if let branch = proc.gitBranch {
                            Label(branch, systemImage: "arrow.triangle.branch")
                        }
                    }
                    .font(.system(size: 19 * scale, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))

                    Spacer(minLength: 0)

                    HStack(spacing: 12 * scale) {
                        if procs.count > 1 {
                            Button {
                                focusedProcessID = procs[(safeIdx - 1 + procs.count) % procs.count].id
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 19 * scale, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .frame(width: 46 * scale, height: 46 * scale)
                                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12 * scale))
                            }
                            .buttonStyle(.plain)

                            Text("\(safeIdx + 1) / \(procs.count)")
                                .font(.system(size: 19 * scale, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.8))

                            Button {
                                focusedProcessID = procs[(safeIdx + 1) % procs.count].id
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 19 * scale, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .frame(width: 46 * scale, height: 46 * scale)
                                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12 * scale))
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        Button { monitor.focusProcess(proc) } label: {
                            Text("\(proc.focusActionLabel) ↗")
                                .font(.system(size: 20 * scale, weight: .heavy))
                                .padding(.horizontal, 24 * scale)
                                .padding(.vertical, 12 * scale)
                                .background(proc.vendor.accentColor, in: RoundedRectangle(cornerRadius: 14 * scale, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(24 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(
                    LinearGradient(
                        colors: [proc.vendor.accentColor.opacity(0.26), proc.vendor.accentColor.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
                        .strokeBorder(proc.vendor.accentColor.opacity(0.85), lineWidth: 2.2)
                )
            }
        }
    }

    // MARK: - Vendor Drilldown

    @ViewBuilder
    private func vendorDrilldownView(_ v: AgentVendor, scale: CGFloat) -> some View {
        let list = monitor.hudSessionProcesses.filter { $0.vendor == v }
        if list.isEmpty {
            Text("현재 실행 중인 \(v.rawValue) 프로세스/탭이 없습니다.")
                .font(.system(size: 22 * scale, weight: .bold))
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 10 * scale) {
                    ForEach(list) { proc in
                        let isWaiting = proc.activityState == .waiting
                        let badgeColor = proc.activityState.color
                        Button { monitor.focusProcess(proc) } label: {
                            HStack(spacing: 14 * scale) {
                                PulseStatusDot(color: badgeColor, active: proc.activityState.isLiveWork)
                                    .scaleEffect(1.35 * scale)
                                VStack(alignment: .leading, spacing: 4 * scale) {
                                    Text(proc.displayTitle)
                                        .font(.system(size: 24 * scale, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(proc.sourceBadge)
                                        .font(.system(size: 16 * scale, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(proc.activityLabel)
                                    .font(.system(size: 16 * scale, weight: .heavy))
                                    .padding(.horizontal, 14 * scale)
                                    .padding(.vertical, 6 * scale)
                                    .background(isWaiting ? Color.orange : badgeColor.opacity(0.28), in: Capsule())
                                    .foregroundStyle(isWaiting ? .black : .white)
                            }
                            .padding(16 * scale)
                            .background(v.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 16 * scale, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16 * scale, style: .continuous)
                                    .strokeBorder(v.accentColor.opacity(0.45), lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
