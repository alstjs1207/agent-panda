import AppKit
import ApplicationServices
import Foundation

struct ChatNavigationFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    init(_ message: String) { self.message = message }
}

enum ChatNavigation {
    static func codexURL(sessionID: String?) -> URL? {
        guard let sessionID, let id = UUID(uuidString: sessionID) else { return nil }
        return URL(string: "codex://threads/\(id.uuidString.lowercased())")
    }

    static func recordings(_ sessions: [DetectedLocalSession], representedBy processes: [AgentProcess]) -> [DetectedLocalSession] {
        var seen = Set(processes.compactMap { $0.linkedSession?.conversationKey })
        return sessions.sorted { $0.modifiedAt > $1.modifiedAt }.filter { seen.insert($0.conversationKey).inserted }
    }

    static func ttyPath(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let tty = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = tty.hasPrefix("/dev/") ? String(tty.dropFirst(5)) : tty
        guard name.hasPrefix("tty"), name.count > 3, name.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }) else { return nil }
        return "/dev/\(name)"
    }

    static func focusTerminal(bundleID: String, tty: String) throws {
        guard let target = ttyPath(tty) else { throw ChatNavigationFailure("이 세션의 터미널 탭을 식별할 수 없습니다.") }
        let condition = "(tty of sessionItem) is \(BrowserTabs.quoted(target))"
        let script: String
        switch bundleID.lowercased() {
        case "com.apple.terminal":
            script = """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with sessionItem in tabs of w
                        if \(condition) then
                            set selected tab of w to sessionItem
                            set index of w to 1
                            activate
                            return "FOUND"
                        end if
                    end repeat
                end repeat
            end tell
            return "NOT_FOUND"
            """
        case "com.googlecode.iterm2":
            script = """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with sessionItem in sessions of t
                            if \(condition) then
                                tell w to select
                                tell t to select
                                tell sessionItem to select
                                activate
                                return "FOUND"
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return "NOT_FOUND"
            """
        default:
            throw ChatNavigationFailure("이 터미널은 세션 탭의 정확한 전환을 지원하지 않습니다.")
        }
        let result = try SystemCommand.run("/usr/bin/osascript", ["-e", script], timeout: 5)
        guard result.status == 0 else {
            throw ChatNavigationFailure("터미널 탭을 확인할 수 없습니다. agent-panda의 터미널 자동화 권한을 확인해 주세요.")
        }
        guard result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "FOUND" else {
            throw ChatNavigationFailure("해당 세션의 터미널 탭이 닫혔거나 이동했습니다.")
        }
    }

    static func focusDesktopWindow(pid: Int32, title: String?) throws {
        guard AXIsProcessTrusted() else {
            if title == nil { return }
            throw ChatNavigationFailure("앱은 열었지만, 해당 창으로 이동하려면 agent-panda의 손쉬운 사용 권한이 필요합니다.")
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.6)
        let windows = (DesktopChatAccessibility.attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        let exact = windows.filter { window in
            guard let title else { return true }
            return DesktopChatAccessibility.attribute(window, kAXTitleAttribute) as? String == title
        }
        guard exact.count == 1, let target = exact.first else {
            throw ChatNavigationFailure("일치하는 대화 창을 하나로 확인할 수 없습니다. 목록을 새로고침해 주세요.")
        }
        guard AXUIElementPerformAction(target, kAXRaiseAction as CFString) == .success else {
            throw ChatNavigationFailure("대화 창을 전면으로 가져오지 못했습니다.")
        }
    }
}
