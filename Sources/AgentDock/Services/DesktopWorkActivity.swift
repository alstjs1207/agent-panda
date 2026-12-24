import AppKit
import ApplicationServices

// Read only explicit agent controls in the same window whose title was sampled.
// A missing control cannot establish that a conversation has finished.
enum DesktopWorkActivity {
    static func state(buttonLabels: [String], vendor: AgentVendor) -> AgentActivityState? {
        let labels = Set(buttonLabels.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let stops: Set<String> = ["stop generating", "stop response", "stop responding", "stop streaming", "생성 중지", "응답 중지", "응답 생성 중지"]
        let approvals: Set<String> = ["allow once", "allow this session", "이번만 허용", "이 세션에서 허용"]
        if [.codex, .claude, .cursor, .windsurf].contains(vendor), !labels.isDisjoint(with: approvals) { return .waiting }
        if !labels.isDisjoint(with: stops) { return .working }
        return nil
    }

    static func read(pid: Int32, vendor: AgentVendor, expectedTitle: String?) -> AgentActivityState? {
        guard vendor != .gemini, vendor != .orca, AXIsProcessTrusted(), let expectedTitle,
              let window = DesktopChatAccessibility.window(pid: pid, timeout: 0.15),
              DesktopChatAccessibility.attribute(window, kAXTitleAttribute) as? String == expectedTitle else { return nil }
        var labels: [String] = []
        var remaining = 600
        let deadline = ProcessInfo.processInfo.systemUptime + 0.4
        func visit(_ element: AXUIElement, depth: Int) {
            guard depth < 18, remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else { return }
            remaining -= 1
            let role = DesktopChatAccessibility.attribute(element, kAXRoleAttribute) as? String
            if role == kAXButtonRole as String,
               DesktopChatAccessibility.attribute(element, kAXEnabledAttribute) as? Bool != false {
                for attribute in [kAXTitleAttribute, kAXDescriptionAttribute] {
                    if let text = DesktopChatAccessibility.attribute(element, attribute) as? String { labels.append(text) }
                }
            }
            let children = DesktopChatAccessibility.attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
            for child in children { visit(child, depth: depth + 1) }
        }
        visit(window, depth: 0)
        guard DesktopChatAccessibility.attribute(window, kAXTitleAttribute) as? String == expectedTitle else { return nil }
        return state(buttonLabels: labels, vendor: vendor)
    }
}
