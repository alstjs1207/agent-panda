import AppKit
import SwiftUI

@MainActor
enum MainWindowReopen {
    private static var openAction: (() -> Void)?

    static func register(_ action: OpenWindowAction) {
        openAction = { action(id: "main") }
    }

    @discardableResult
    static func show() -> Bool {
        guard let openAction else { return false }
        openAction()
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    static func show(using action: OpenWindowAction) {
        register(action)
        show()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        GlobalHotkeyManager.shared.start {
            if !MainWindowReopen.show() { NSApp.activate(ignoringOtherApps: true) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        !MainWindowReopen.show()
    }
}

@main
struct AgentDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = DataStore()
    @StateObject private var monitor = ProcessMonitor()

    var body: some Scene {
        Window("agent-panda", id: "main") {
            MainView()
                .environmentObject(store)
                .environmentObject(monitor)
        }
        .defaultSize(width: 1060, height: 700)
        .commands {
            CommandMenu("빠른 앱 실행") {
                ForEach(DataStore.shortcutSlots, id: \.self) { num in
                    if let app = store.shortcutApp(at: num) {
                        Button(app.name) { store.launchAppByShortcut(num) }
                            .keyboardShortcut(KeyEquivalent(Character("\(num)")), modifiers: .command)
                    }
                }
            }
            CommandMenu("래서판다") {
                CompanionPreviewMenuButton(monitor: monitor)
            }
        }

        Window("agent-panda 위젯", id: "desktop-widget") {
            DesktopWidgetView()
                .environmentObject(store)
                .environmentObject(monitor)
        }
        .defaultSize(width: 340, height: 360)

        Window("agent-panda 3.5\" HUD", id: "mini-monitor") {
            MiniMonitorView()
                .environmentObject(store)
                .environmentObject(monitor)
        }
        .defaultSize(width: 960, height: 540)
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView()
        }

        MenuBarExtra {
            VStack(alignment: .leading, spacing: 8) {
                Text("agent-panda · 감지 \(monitor.agentProcesses.count)개").font(.headline)
                MainWindowOpenButton()
                SettingsLink { Label("설정…", systemImage: "gearshape") }
                if !monitor.companionProposals.isEmpty {
                    CompanionInboxMenuButton(monitor: monitor)
                }
                Divider()
                Text("앱으로 이동").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(store.apps.filter { $0.isPinned && $0.launchKind != .cliCommand }.prefix(6)) { app in
                    Button { store.recordLaunch(app) } label: {
                        HStack {
                            Text(app.name)
                            Spacer()
                            if let idx = app.shortcutIndex { Text("⌘\(idx)").font(.caption2.monospaced()).foregroundStyle(.secondary) }
                        }
                    }
                }
                Divider()
                Text("CLI / 터미널").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(store.apps.filter { $0.isPinned && $0.launchKind == .cliCommand }.prefix(4)) { app in
                    Button { store.recordLaunch(app) } label: {
                        HStack {
                            Text(app.name)
                            Spacer()
                            if let idx = app.shortcutIndex { Text("⌘\(idx)").font(.caption2.monospaced()).foregroundStyle(.secondary) }
                        }
                    }
                }
                Divider()
                Button("3.5\" 미니 모니터 스냅") { AppLauncher.snapMiniWindowToSecondaryScreen() }
                CompanionPreviewMenuButton(monitor: monitor)
                Toggle("래서판다 질문", isOn: Binding(
                    get: { monitor.companionEnabled },
                    set: { monitor.setCompanionEnabled($0) }
                ))
                Button("종료") { NSApp.terminate(nil) }
            }
            .padding(12).frame(width: 240)
        } label: { MenuBarStatusLabel(monitor: monitor) }
        .menuBarExtraStyle(.window)
    }
}

private struct MainWindowOpenButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            MainWindowReopen.show(using: openWindow)
        } label: {
            Label("메인 홈 열기", systemImage: "house")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.borderedProminent)
    }
}

private struct MenuBarStatusLabel: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var monitor: ProcessMonitor

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "sparkles.rectangle.stack")
            if !monitor.agentProcesses.isEmpty { Text("\(monitor.agentProcesses.count)") }
        }
        .onAppear { MainWindowReopen.register(openWindow) }
    }
}

private struct CompanionInboxMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var monitor: ProcessMonitor

    var body: some View {
        if let proposal = monitor.companionProposals.first {
            Button {
                monitor.presentCompanionProposal(id: proposal.id)
                openWindow(id: "mini-monitor")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("래서판다 질문 \(monitor.companionProposals.count)개 보기", systemImage: "bubble.left.fill")
            }
        }
    }
}

private struct CompanionPreviewMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var monitor: ProcessMonitor

    var body: some View {
        Menu("래서판다 질문 화면 테스트") {
            Button("입력 대기 화면 (Codex)") {
                monitor.presentCompanionPreview(vendor: .codex, kind: .waiting)
                openWindow(id: "mini-monitor")
                NSApp.activate(ignoringOtherApps: true)
            }
            Divider()
            ForEach([AgentVendor.codex, .claude, .orca, .gemini, .other]) { vendor in
                Button("\(vendor == .other ? "기타 에이전트" : vendor.rawValue) 배경") {
                    monitor.presentCompanionPreview(vendor: vendor)
                    openWindow(id: "mini-monitor")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }
}
