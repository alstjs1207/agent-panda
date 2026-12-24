import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var hotkeys = GlobalHotkeyManager.shared
    @State private var isRecording = false

    var body: some View {
        Form {
            Section("단축키") {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("홈 열기")
                        Text("어느 앱에서든 agent-panda 홈을 엽니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { isRecording = true } label: {
                        Text(hotkeys.shortcut.displayName)
                            .font(.system(.body, design: .monospaced))
                            .frame(minWidth: 100)
                    }
                    .help("클릭한 뒤 새 단축키를 누르세요")
                    .accessibilityLabel("홈 열기 단축키 변경: \(hotkeys.shortcut.displayName)")
                }
                Button("기본값으로 복원 (⌥Space)") { hotkeys.setShortcut(.default) }
                    .disabled(hotkeys.shortcut == .default && hotkeys.registrationError == nil)
                Text("⌘, ⌥, ⌃ 중 하나 이상과 다른 키를 조합하세요. 변경 사항은 즉시 적용되고 자동 저장됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = hotkeys.registrationError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 300)
        .sheet(isPresented: $isRecording) { HomeShortcutRecorder(hotkeys: hotkeys) }
    }
}

private struct HomeShortcutRecorder: View {
    @ObservedObject var hotkeys: GlobalHotkeyManager
    @Environment(\.dismiss) private var dismiss
    @State private var eventMonitor: Any?
    @State private var inputError: String?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "keyboard").font(.largeTitle).foregroundStyle(.secondary)
            Text("홈을 열 단축키를 누르세요").font(.headline)
            Text("⌘, ⌥, ⌃ 중 하나 이상과 다른 키를 함께 누르세요.\nEsc를 누르면 취소합니다.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let error = inputError ?? hotkeys.registrationError {
                Text(error).font(.callout).foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
            Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .frame(width: 420)
        .onAppear {
            hotkeys.suspendForRecording()
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard NSApp.isActive, NSApp.keyWindow?.sheetParent != nil else { return event }
                if event.keyCode == 53 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                    dismiss()
                } else if let candidate = HomeShortcut(event: event) {
                    inputError = nil
                    if hotkeys.setShortcut(candidate) { dismiss() }
                } else {
                    inputError = "⌘, ⌥, ⌃ 중 하나 이상과 다른 키를 함께 눌러 주세요."
                }
                return nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in dismiss() }
        .onDisappear {
            if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
            eventMonitor = nil
            hotkeys.resumeAfterRecording()
        }
    }
}
