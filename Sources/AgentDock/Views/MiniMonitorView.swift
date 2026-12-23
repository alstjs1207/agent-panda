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

    private var coreVendors: [AgentVendor] { [.gemini, .codex, .claude] }
    private var usageOrderedVendors: [AgentVendor] { [.claude, .codex, .gemini] }

    private var groupedVendors: [(vendor: AgentVendor, procs: [AgentProcess], waiting: Int, working: Int, quota: AgentQuotaUsage, logs: Int)] {
        coreVendors.map { v in
            let list = monitor.agentProcesses.filter { $0.vendor == v }
            let logs = monitor.detectedLocalSessions.filter { $0.vendor == v }.count
            let quota = monitor.quotaUsage(for: v)
            return (
                v,
                list,
                list.filter { $0.activityState == .waiting }.count,
                list.filter { $0.activityState == .working }.count,
                quota,
                logs
            )
        }
    }

    private var waitingProcs: [AgentProcess] {
        monitor.agentProcesses.filter { $0.activityState == .waiting }
    }

    private func targetHUDWindow() -> NSWindow? {
        guard !isPreview else { return nil }
        return hostWindow ?? AppLauncher.findHUDWindow()
    }

    /// 네이티브 macOS 전체 화면(.fullScreenPrimary)을 허용하고, 전체 화면 진입 시 항상 위 고정(.floating)을 자동 해제
    private func applyWindowLevel(_ floating: Bool) {
        guard let win = targetHUDWindow() else { return }
        win.styleMask.insert(.resizable)
        let currentlyFullScreen = win.styleMask.contains(.fullScreen)
        isFullScreen = currentlyFullScreen
        if currentlyFullScreen {
            isPinnedOnTop = false
            win.level = .normal
            win.collectionBehavior = [.fullScreenPrimary, .managed]
        } else if floating {
            win.level = .floating
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            win.level = .normal
            win.collectionBehavior = [.fullScreenPrimary, .managed]
        }
    }

    private func toggleNativeFullScreen() {
        if isPreview {
            onOpenDedicatedWindow?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                AppLauncher.toggleHUDFullScreen()
            }
            return
        }
        guard let win = targetHUDWindow() else { return }
        if !win.styleMask.contains(.fullScreen) {
            isPinnedOnTop = false
        }
        AppLauncher.toggleHUDFullScreen(win)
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
                            color: !waitingProcs.isEmpty ? .orange : (monitor.agentProcesses.isEmpty ? .gray : .green),
                            active: !monitor.agentProcesses.isEmpty
                        )
                        .scaleEffect(1.45 * scale)
                        .frame(width: 24 * scale, height: 24 * scale)

                        Text("3.5\" HUD")
                            .font(.system(size: 24 * scale, weight: .heavy))
                            .foregroundStyle(.white)

                        if !monitor.agentProcesses.isEmpty {
                            Text("\(monitor.agentProcesses.count) LIVE")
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
                        .help(isFullScreen ? "전체 화면에서는 고정 비활성" : "항상 위 고정 (끄면 전체 화면 가능)")

                        Button(action: toggleNativeFullScreen) {
                            Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 16 * scale, weight: .semibold))
                                .foregroundStyle(isFullScreen ? Color(hex: "4ADE80") ?? .green : Color.white.opacity(0.75))
                                .frame(width: 34 * scale, height: 34 * scale)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isFullScreen ? "전체 화면 종료" : "전체 화면 전환")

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
                            Text("실시간 \(monitor.agentProcesses.count) · 로그 \(monitor.detectedLocalSessions.count)")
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
                }
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: isPortrait)
        .onAppear {
            if !isPreview {
                applyWindowLevel(isPinnedOnTop)
            }
            monitor.refreshQuotaUsage(force: false)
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

    // MARK: - Mode 1: High-Contrast Glanceable Vendor Cards (Quota-Powered)

    @ViewBuilder
    private func overviewGridView(scale: CGFloat) -> some View {
        let content = ForEach(groupedVendors, id: \.vendor) { item in
            let isActive = !item.procs.isEmpty
            let isWaiting = item.waiting > 0
            let isWorking = item.working > 0
            let statusColor: Color = isWaiting
                ? Color(hex: "FF9F0A") ?? .orange
                : (isActive ? (Color(hex: "30D158") ?? .green) : Color.white.opacity(0.35))
            let statusText: String = isWaiting
                ? "응답 대기 \(item.waiting)"
                : (isWorking ? "CPU 활동" : (isActive ? "실행 중" : "대기 중"))
            let cardTintColor: Color = isWaiting ? .orange : (isActive ? item.vendor.accentColor : .white)
            let pct = item.quota.usedPercent
            let barRatio = item.quota.isOfficialQuota ? Double(pct) / 100.0 : 0
            let barAccent: Color = pct >= 80 ? .orange : (pct > 0 || isActive ? cardTintColor : Color.white.opacity(0.2))
            let topProcs = Array(item.procs.prefix(2))
            let extraCount = max(0, item.procs.count - 2)

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    selectedVendor = item.vendor
                }
            } label: {
                VStack(alignment: .leading, spacing: 11 * scale) {
                    // Top Row: Large Vendor Icon + Vivid Status Pill Badge
                    HStack(alignment: .center, spacing: 8 * scale) {
                        VendorIconView(vendor: item.vendor, size: 52 * scale)
                            .shadow(color: isActive ? item.vendor.accentColor.opacity(0.55) : .clear, radius: 10 * scale, y: 2 * scale)
                        Spacer(minLength: 4 * scale)
                        HStack(spacing: 6 * scale) {
                            PulseStatusDot(color: statusColor, active: isActive)
                                .scaleEffect(1.15 * scale)
                                .frame(width: 16 * scale, height: 16 * scale)
                            Text(statusText)
                                .font(.system(size: 15 * scale, weight: .heavy))
                                .foregroundStyle(isWaiting ? .black : (isActive ? .white : .white.opacity(0.5)))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12 * scale)
                        .padding(.vertical, 6 * scale)
                        .background(
                            isWaiting
                                ? Color.orange
                                : (isActive ? statusColor.opacity(0.28) : Color.white.opacity(0.08)),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    isWaiting ? Color.orange : (isActive ? statusColor.opacity(0.75) : Color.white.opacity(0.12)),
                                    lineWidth: 1.2
                                )
                        )
                    }

                    // Vendor Title + Giant Hero Session Count
                    HStack(alignment: .firstTextBaseline, spacing: 8 * scale) {
                        Text(item.vendor.rawValue)
                            .font(.system(size: 30 * scale, weight: .heavy))
                            .foregroundStyle(isActive ? .white : .white.opacity(0.58))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        Spacer(minLength: 4 * scale)

                        if isActive {
                            HStack(alignment: .firstTextBaseline, spacing: 3 * scale) {
                                Text("\(item.procs.count)")
                                    .font(.system(size: 34 * scale, weight: .black, design: .monospaced))
                                    .foregroundStyle(isWaiting ? (Color(hex: "FF9F0A") ?? .orange) : item.vendor.accentColor)
                                Text("세션")
                                    .font(.system(size: 14 * scale, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        } else {
                            Text("OFF")
                                .font(.system(size: 18 * scale, weight: .black, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.28))
                        }
                    }

                    // Highlighted Current Topics Box (up to 2 active chats)
                    activeTopicsBox(
                        topProcs: topProcs,
                        extraCount: extraCount,
                        isActive: isActive,
                        cardTintColor: cardTintColor,
                        scale: scale
                    )

                    if let proc = topProcs.first, !proc.chatTurn.isEmpty {
                        ChatPreviewLines(proc: proc, scale: scale * 0.78, isHUD: true, lineLimit: 1)
                    }

                    // Thick Quota Usage Bar + Weekly / 5-Hour % & Short Reset
                    VStack(spacing: 8 * scale) {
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
                        .frame(height: 12 * scale)

                        HStack {
                            Text("\(item.quota.shortWindow) \(item.quota.percentLabel)")
                                .font(.system(size: 17 * scale, weight: .bold, design: .monospaced))
                                .foregroundStyle(pct > 0 ? .white.opacity(0.95) : .white.opacity(0.45))
                            Spacer()
                            Text(item.quota.shortResetLabel)
                                .font(.system(size: 14 * scale, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(18 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                .overlay(
                    RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
                        .strokeBorder(
                            isWaiting
                                ? Color.orange.opacity(0.95)
                                : (isActive ? item.vendor.accentColor.opacity(0.8) : Color.white.opacity(0.12)),
                            lineWidth: isActive ? 2.2 : 1.2
                        )
                )
            }
            .buttonStyle(.plain)
        }

        if isPortrait {
            VStack(spacing: 14 * scale) { content }
        } else {
            HStack(spacing: 14 * scale) { content }
        }
    }

    @ViewBuilder
    private func activeTopicsBox(
        topProcs: [AgentProcess],
        extraCount: Int,
        isActive: Bool,
        cardTintColor: Color,
        scale: CGFloat
    ) -> some View {
        let isSingle = topProcs.count == 1
        let barHeight: CGFloat = (isSingle ? 28 : 20) * scale
        let titleSize: CGFloat = (isSingle ? 16 : 14.5) * scale

        VStack(alignment: .leading, spacing: 6 * scale) {
            if topProcs.isEmpty {
                HStack(spacing: 8 * scale) {
                    RoundedRectangle(cornerRadius: 2 * scale)
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 4 * scale, height: 22 * scale)
                    Text("열린 세션 없음")
                        .font(.system(size: 15 * scale, weight: .medium))
                        .foregroundStyle(.white.opacity(0.35))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(Array(topProcs.enumerated()), id: \.element.id) { idx, proc in
                    let rowColor: Color = proc.activityState == .waiting
                        ? (Color(hex: "FF9F0A") ?? .orange)
                        : (proc.activityState == .working ? (Color(hex: "30D158") ?? .green) : cardTintColor)
                    if idx > 0 {
                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 1)
                    }
                    HStack(spacing: 8 * scale) {
                        RoundedRectangle(cornerRadius: 2 * scale)
                            .fill(rowColor)
                            .frame(width: 4 * scale, height: barHeight)
                        Text(proc.displayTitle)
                            .font(.system(size: titleSize, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.93))
                            .lineLimit(isSingle ? 2 : 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if idx == topProcs.count - 1 && extraCount > 0 {
                            Text("+\(extraCount)")
                                .font(.system(size: 12 * scale, weight: .bold, design: .monospaced))
                                .foregroundStyle(cardTintColor)
                                .padding(.horizontal, 6 * scale)
                                .padding(.vertical, 2 * scale)
                                .background(cardTintColor.opacity(0.18), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 9 * scale)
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
                let quota = monitor.quotaUsage(for: vendor)
                let pct = quota.usedPercent
                let share = pct > 0 ? min(1.0, max(0.05, Double(pct) / 100.0)) : 0.0
                let accent: Color = pct >= 80 ? (Color(hex: "FF9F0A") ?? .orange) : vendor.accentColor

                VStack(alignment: .leading, spacing: 12 * scale) {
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
                                    Text("주간 \(percent)% 사용" + (!quota.isStale ? quota.weeklyResetText.map { " · \($0)" } ?? "" : ""))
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
        }
    }

    // MARK: - Mode 3: Single-Agent Focus Mode (Giant Telemetry)

    private func focusHudView(scale: CGFloat) -> some View {
        let procs = monitor.agentProcesses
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
                let statusColor: Color = isWaiting ? .orange : (Color(hex: "30D158") ?? .green)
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
                        Text(proc.activityState.rawValue)
                            .font(.system(size: 18 * scale, weight: .heavy))
                            .padding(.horizontal, 16 * scale)
                            .padding(.vertical, 8 * scale)
                            .background(isWaiting ? Color.orange : statusColor.opacity(0.28), in: Capsule())
                            .foregroundStyle(isWaiting ? .black : .white)
                    }

                    Text(proc.displayTitle)
                        .font(.system(size: 26 * scale, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    ChatPreviewLines(proc: proc, scale: scale, isHUD: true, lineLimit: 2)
                    if proc.chatTurn.isEmpty,
                       proc.bundleIdentifier == GeminiDesktopChat.bundleID,
                       let help = monitor.geminiPreviewHint {
                        Text(help)
                            .font(.system(size: 13 * scale))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2)
                    }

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
        let list = monitor.agentProcesses.filter { $0.vendor == v }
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
                        let badgeColor: Color = isWaiting ? .orange : (Color(hex: "30D158") ?? .green)
                        Button { monitor.focusProcess(proc) } label: {
                            HStack(spacing: 14 * scale) {
                                PulseStatusDot(color: badgeColor, active: true)
                                    .scaleEffect(1.35 * scale)
                                VStack(alignment: .leading, spacing: 4 * scale) {
                                    Text(proc.displayTitle)
                                        .font(.system(size: 20 * scale, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(proc.sourceBadge)
                                        .font(.system(size: 16 * scale, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                    ChatPreviewLines(proc: proc, scale: scale, isHUD: true, lineLimit: 2)
                                }
                                Spacer()
                                Text(proc.activityState.rawValue)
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
