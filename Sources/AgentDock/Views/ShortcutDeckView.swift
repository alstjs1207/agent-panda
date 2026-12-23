import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Stream Deck Style App Shortcut Deck Screen

struct ShortcutDeckScreen: View {
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    @Binding var showQuickAdd: Bool
    let searchText: String

    @State private var editingSlot: Int? = nil
    @State private var dropTargetSlot: Int? = nil
    @State private var slotFrames: [Int: CGRect] = [:]
    @GestureState private var draggedCard: ShortcutDragPreview?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    private var nextEmptySlot: Int? {
        DataStore.shortcutSlots.first { store.shortcutApp(at: $0) == nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("앱 · 단축키")
                                .font(.system(size: 24, weight: .bold))
                            Text("DECK")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                        Text("⌘1~⌘9 단축키 덱, 원클릭 워크스페이스, 등록된 모든 앱을 한곳에서 관리합니다.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let empty = nextEmptySlot {
                        Button {
                            editingSlot = empty
                        } label: {
                            Label("빈 슬롯(⌘\(empty)) 등록", systemImage: "plus.square.fill")
                        }
                        .buttonStyle(.bordered)
                    }
                    Button {
                        showQuickAdd = true
                    } label: {
                        Label("간편 앱 추가", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }

                // Section 1: 3x3 Stream Deck Keycap Grid (⌘1 ~ ⌘9)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("앱 단축키 덱 (⌘1 ~ ⌘9)")
                            .font(.headline)
                        Spacer()
                        Text("카드를 끌어 순서 변경 · .app을 끌어 등록")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(DataStore.shortcutSlots, id: \.self) { slot in
                            deckSlotCard(slot: slot, assignedApp: store.shortcutApp(at: slot))
                        }
                    }
                    .padding(18)
                    .overlay(alignment: .topLeading) {
                        if let drag = draggedCard {
                            Label(drag.name, systemImage: "line.3.horizontal")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                                .fixedSize()
                                .position(x: drag.location.x + 12, y: drag.location.y + 12)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .coordinateSpace(name: ShortcutDeckSpace.deck)
                    .onPreferenceChange(ShortcutSlotFrames.self) { slotFrames = $0 }
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color.primary.opacity(0.035))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                }

                // Quick-Dock Strip: Currently Running Mac Apps -> 1-Click Assign to Next Empty Slot
                let unassignedRunning = monitor.runningMacAppsSnapshot.filter { snap in
                    !store.apps.contains(where: { $0.shortcutIndex != nil && $0.name.lowercased() == snap.name.lowercased() })
                }
                if !unassignedRunning.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("현재 실행 중인 Mac 앱 빠르게 덱에 꽂기")
                                .font(.headline)
                            Spacer()
                            if let empty = nextEmptySlot {
                                Text("클릭 시 ⌘\(empty) 슬롯에 등록")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("모든 슬롯(⌘1~⌘9)이 채워져 있습니다")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(unassignedRunning.prefix(12), id: \.path) { item in
                                    Button {
                                        if let empty = nextEmptySlot {
                                            store.assignNewMacApp(toSlot: empty, name: item.name, path: item.path, bundleId: item.bundleId)
                                        }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                                                .resizable()
                                                .frame(width: 22, height: 22)
                                            Text(item.name)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                            Image(systemName: "plus.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        .padding(.horizontal, 11).padding(.vertical, 8)
                                        .background(.regularMaterial, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(nextEmptySlot == nil)
                                }
                            }
                        }
                    }
                }

                // Section 2: One-Click Workspaces & 50:50 Window Split
                if !store.workspaces.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("원클릭 워크스페이스").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                            ForEach(Array(store.workspaces.enumerated()), id: \.element.id) { idx, w in
                                HStack(spacing: 12) {
                                    Image(systemName: w.iconName)
                                        .foregroundStyle(.white)
                                        .frame(width: 38, height: 38)
                                        .background(w.accentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(w.name).font(.subheadline.bold())
                                        Text(w.description).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Button("모두 실행") { store.launchWorkspace(w) }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                }
                                .padding(14)
                                .interactiveCard(cornerRadius: 15, accent: w.accentColor)
                                .staggerAppear(idx)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("화면 50:50 자동 분할 배치").font(.headline)
                    HStack(spacing: 10) {
                        Button("Codex | Claude") { AgentOrchestrator.tileSideBySide(leftAppName: "Codex", rightAppName: "Claude") }
                            .buttonStyle(.bordered)
                        Button("Claude | Aside") { AgentOrchestrator.tileSideBySide(leftAppName: "Claude", rightAppName: "Aside") }
                            .buttonStyle(.bordered)
                        Button("Terminal | Claude") { AgentOrchestrator.tileSideBySide(leftAppName: "Terminal", rightAppName: "Claude") }
                            .buttonStyle(.bordered)
                    }
                }

                // Section 3: Full App & CLI Library (우선순위 순)
                let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                let desktopApps = monitor.sortAppsByPriority(store.apps.filter {
                    $0.launchKind != .cliCommand && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q))
                })
                let cliApps = monitor.sortAppsByPriority(store.apps.filter {
                    $0.launchKind == .cliCommand && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q))
                })

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("전체 앱 (데스크탑 · 웹 앱)").font(.headline)
                        Text("우선순위 순")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                        ForEach(desktopApps) { app in
                            AppListTile(
                                app: app,
                                isRunning: monitor.isAppRunning(app),
                                onLaunch: {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                        store.recordLaunch(app)
                                    }
                                },
                                onQuit: { AppLauncher.quit(app) },
                                onDelete: { store.deleteApp(app) }
                            )
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("CLI / 터미널").font(.headline)
                        Text("우선순위 순")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                        ForEach(cliApps) { app in
                            AppListTile(
                                app: app,
                                isRunning: monitor.isAppRunning(app),
                                onLaunch: {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                        store.recordLaunch(app)
                                    }
                                },
                                onQuit: { AppLauncher.quit(app) },
                                onDelete: { store.deleteApp(app) }
                            )
                        }
                    }
                }
            }
            .padding(26)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        if let info = AppLauncher.appInfo(from: url) {
                            store.quickAddMacApp(name: info.name, path: info.path, bundleId: info.bundleId)
                        }
                    }
                }
            }
            return true
        }
        .sheet(item: Binding(
            get: { editingSlot.map { SlotSelection(id: $0) } },
            set: { editingSlot = $0?.id }
        )) { sel in
            SlotAssignSheet(slot: sel.id)
        }
    }

    @ViewBuilder
    private func deckSlotCard(slot: Int, assignedApp: ManagedApp?) -> some View {
        let isDropTarget = dropTargetSlot == slot || draggedCard.map {
            $0.source != slot && destination(at: $0.location) == slot
        } == true
        Group {
            if let app = assignedApp {
                DeckFilledSlotTile(
                    slot: slot,
                    app: app,
                    isRunning: monitor.isAppRunning(app),
                    isDropTarget: isDropTarget,
                    onLaunch: { store.recordLaunch(app) },
                    onEdit: { editingSlot = slot },
                    onClear: { store.clearShortcut(slot) },
                    onDelete: { store.deleteApp(app) }
                )
                .opacity(draggedCard?.source == slot ? 0.55 : 1)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8, coordinateSpace: .named(ShortcutDeckSpace.deck))
                        .updating($draggedCard) { value, state, _ in
                            state = ShortcutDragPreview(source: slot, name: app.name, location: value.location)
                        }
                        .onEnded { value in
                            guard let destination = destination(at: value.location) else { return }
                            withAnimation(.easeInOut(duration: 0.18)) {
                                store.moveShortcut(app.id, from: slot, to: destination)
                            }
                        }
                )
            } else {
                Button {
                    editingSlot = slot
                } label: {
                    VStack(spacing: 10) {
                        HStack {
                            Spacer()
                            KbdBadge(text: "⌘\(slot)")
                        }
                        Spacer()
                        Image(systemName: "plus.circle.dashed")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(isDropTarget ? Color.accentColor : Color.secondary)
                        VStack(spacing: 2) {
                            Text("빈 슬롯")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("클릭하거나 앱을 끌어 놓기")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 168)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(isDropTarget ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.02))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                isDropTarget ? Color.accentColor : Color.primary.opacity(0.16),
                                style: StrokeStyle(lineWidth: isDropTarget ? 2 : 1.2, dash: [6, 5])
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(AppTileButtonStyle())
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: ShortcutSlotFrames.self, value: [slot: proxy.frame(in: .named(ShortcutDeckSpace.deck))])
            }
        }
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { dropTargetSlot == slot },
            set: { dropTargetSlot = $0 ? slot : (dropTargetSlot == slot ? nil : dropTargetSlot) }
        )) { providers in
            let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
            for provider in files {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        if let info = AppLauncher.appInfo(from: url) {
                            store.assignNewMacApp(toSlot: slot, name: info.name, path: info.path, bundleId: info.bundleId)
                        }
                    }
                }
            }
            return !files.isEmpty
        }
    }

    private func destination(at location: CGPoint) -> Int? {
        slotFrames.first { $0.value.contains(location) }?.key
    }
}

private enum ShortcutDeckSpace { case deck }

private struct ShortcutDragPreview {
    let source: Int
    let name: String
    let location: CGPoint
}

private struct ShortcutSlotFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct DeckFilledSlotTile: View {
    let slot: Int
    let app: ManagedApp
    let isRunning: Bool
    let isDropTarget: Bool
    let onLaunch: () -> Void
    let onEdit: () -> Void
    let onClear: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false
    @State private var launchFlash = false

    private func triggerLaunch() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.52)) {
            launchFlash = true
        }
        onLaunch()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(.easeOut(duration: 0.22)) {
                launchFlash = false
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: triggerLaunch) {
                VStack(spacing: 10) {
                    HStack {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isRunning ? Color.green : Color.gray.opacity(0.35))
                                .frame(width: 7, height: 7)
                            Text(isRunning ? "실행 중" : app.launchKind.rawValue)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(isRunning ? .green : .secondary)
                        }
                        Spacer()
                        KbdBadge(text: "⌘\(slot)")
                    }

                    Spacer(minLength: 4)

                    NativeAppIconView(app: app, size: 52)
                        .scaleEffect(launchFlash ? 1.14 : (isHovering ? 1.05 : 1.0))
                        .animation(.spring(response: 0.24, dampingFraction: 0.56), value: launchFlash)
                        .animation(.easeOut(duration: 0.16), value: isHovering)

                    VStack(spacing: 2) {
                        Text(app.name)
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(app.launchKind == .cliCommand ? "$ \(app.target)" : app.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 168)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            launchFlash
                                ? app.accentColor.opacity(0.18)
                                : Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.92 : 0.76)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            isDropTarget
                                ? Color.accentColor
                                : (launchFlash ? app.accentColor : (isHovering ? app.accentColor.opacity(0.55) : Color.primary.opacity(0.08))),
                            lineWidth: (isDropTarget || launchFlash) ? 2.2 : 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(AppTileButtonStyle())
            .help(isRunning ? "클릭하여 \(app.name)으로 이동 (⌘\(slot))" : "클릭하여 \(app.name) 실행 (⌘\(slot))")

            if isHovering {
                HStack(spacing: 4) {
                    Button(action: onEdit) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .help("⌘\(slot) 슬롯 앱 변경")

                    Button(action: onClear) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.92), in: Circle())
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .help("⌘\(slot) 슬롯 비우기")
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
            Button("실행 / 이동") { triggerLaunch() }
            Button("다른 앱으로 교체…") { onEdit() }
            Button("슬롯 비우기") { onClear() }
            Divider()
            Button("앱 목록에서 삭제", role: .destructive) { onDelete() }
        }
    }
}

private struct SlotSelection: Identifiable {
    let id: Int
}

struct SlotAssignSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: DataStore
    @EnvironmentObject var monitor: ProcessMonitor
    let slot: Int

    @State private var customName = ""
    @State private var customTarget = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("⌘\(slot) 슬롯에 앱 등록", systemImage: "square.grid.3x3.fill")
                    .font(.headline)
                Spacer()
                Button("닫기") { dismiss() }
            }

            Button {
                if let picked = AppLauncher.pickLocalApp() {
                    store.assignNewMacApp(toSlot: slot, name: picked.name, path: picked.path, bundleId: picked.bundleId)
                    dismiss()
                }
            } label: {
                Label("Finder에서 .app 직접 선택", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity)
                    .padding(8)
            }
            .buttonStyle(.borderedProminent)

            Text("등록된 앱에서 선택")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.apps) { app in
                        Button {
                            store.assignShortcut(slot, to: app.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                NativeAppIconView(app: app, size: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(app.name).font(.subheadline.weight(.medium))
                                    Text(app.launchKind.rawValue).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let cur = app.shortcutIndex {
                                    KbdBadge(text: cur == slot ? "현재 ⌘\(slot)" : "⌘\(cur)에서 이동")
                                } else {
                                    Text("배정").font(.caption).foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 150)

            Divider()

            Text("현재 실행 중인 Mac 앱에서 바로 추가")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 5) {
                    ForEach(monitor.runningMacAppsSnapshot, id: \.path) { item in
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                                .resizable().frame(width: 20, height: 20)
                            Text(item.name).font(.caption)
                            Spacer()
                            Button("⌘\(slot) 등록") {
                                store.assignNewMacApp(toSlot: slot, name: item.name, path: item.path, bundleId: item.bundleId)
                                dismiss()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .frame(height: 110)

            Divider()

            Text("웹 URL 또는 CLI 명령어 등록")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            HStack {
                TextField("이름", text: $customName).textFieldStyle(.roundedBorder)
                TextField("https://... 또는 cli 명령어", text: $customTarget).textFieldStyle(.roundedBorder)
                Button("등록") {
                    guard !customName.isEmpty, !customTarget.isEmpty else { return }
                    store.assignNewTarget(toSlot: slot, name: customName, target: customTarget)
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
