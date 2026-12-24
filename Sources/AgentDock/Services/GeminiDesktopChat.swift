import ApplicationServices
import AppKit
import Foundation

enum GeminiDesktopChat {
    static let bundleID = "com.google.GeminiMacOS"

    struct Node {
        let role: String
        var text: String? = nil
        var identifier: String? = nil
        var children: [Node] = []

        var isGeneratedImage: Bool {
            identifier?.hasPrefix("tab_stop_rich_image_card") == true
        }

        var isReplyControl: Bool {
            guard let identifier else { return false }
            return identifier == "copy-button" || identifier.hasPrefix("thumb-up-") || identifier.hasPrefix("thumb-down-")
        }

        var content: String? {
            let cleaned = text?.replacingOccurrences(of: "\u{fffc}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    struct Snapshot: Sendable {
        let messages: [GeminiMessage]
        let isGenerating: Bool

        var activityState: AgentActivityState {
            if isGenerating { return .working }
            if latestReplyIsComplete { return .completed }
            return .unknown
        }

        var latestReplyIsComplete: Bool {
            !isGenerating && messages.last?.isUser == false && messages.last?.hasFinalReplyControls == true
        }
    }

    static func read(pid: Int32) throws -> Snapshot {
        guard pid > 1, NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == bundleID else {
            throw AgentSessionRequest.LaunchError("Gemini 앱이 종료되었습니다. 다시 열고 스캔해 주세요.")
        }
        guard AXIsProcessTrusted() else {
            throw AgentSessionRequest.LaunchError("시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 agent-panda를 허용한 뒤 다시 읽어 주세요.")
        }
        guard let window = chatWindow(pid: pid) else {
            throw AgentSessionRequest.LaunchError("Gemini에서 읽을 대화를 한 창에 열어 주세요.")
        }
        var remaining = 2_500
        let deadline = ProcessInfo.processInfo.systemUptime + 6
        let tree = readNode(window, depth: 0, remaining: &remaining, deadline: deadline)
        let messages = transcript(in: tree)
        let generating = flatten(tree).contains { $0.identifier == "stop_button" }
        guard !messages.isEmpty || generating else {
            throw AgentSessionRequest.LaunchError("열린 Gemini 창에서 질문이나 답변 텍스트를 찾지 못했습니다. 읽을 대화가 화면에 열린 상태인지 확인해 주세요.")
        }
        return Snapshot(messages: messages, isGenerating: generating)
    }

    static func frontChatTitle(pid: Int32) -> String? {
        guard AXIsProcessTrusted(), let window = chatWindow(pid: pid) else { return nil }
        return DesktopChatAccessibility.attribute(window, kAXTitleAttribute) as? String
    }

    private static func chatWindow(pid: Int32) -> AXUIElement? {
        guard let front = DesktopChatAccessibility.window(pid: pid, timeout: 0.5) else { return nil }
        func isChat(_ element: AXUIElement) -> Bool {
            guard let title = DesktopChatAccessibility.attribute(element, kAXTitleAttribute) as? String else { return false }
            return title == "Gemini" || title.hasPrefix("Gemini - ")
        }
        if isChat(front) { return front }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let windows = DesktopChatAccessibility.attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let chat = windows.first(where: isChat) { return chat }
        let frontTitle = DesktopChatAccessibility.attribute(front, kAXTitleAttribute) as? String
        return GeminiAppUsage.isUsagePanel(frontTitle) ? nil : front
    }

    static func transcript(in window: Node) -> [GeminiMessage] {
        // The conversation is the scroll area with heading rows. Sidebar rows and the composer are separate.
        let areas = descendants(of: window, withRole: "AXScrollArea")
        let groups = areas.map { area in
            messages(in: descendants(of: area, withRole: "AXRow", skipping: "AXScrollArea"))
        }
        return groups.filter { $0.contains(where: \.isUser) }.max(by: { $0.count < $1.count }) ?? []
    }

    private static func messages(in rows: [Node]) -> [GeminiMessage] {
        let parts = rows.map(flatten)
        let hasReplyControls = parts.joined().contains { $0.isReplyControl || $0.isGeneratedImage }
        var messages: [GeminiMessage] = []
        for (index, row) in rows.enumerated() {
            let elements = parts[index]
            let hasImage = elements.contains(where: \.isGeneratedImage)
            let hasFinalReplyControls = elements.contains(where: \.isReplyControl)
            let isReply = hasImage || hasFinalReplyControls
            let headings = elements.filter { $0.role == "AXHeading" }.compactMap(\.content)
            let isUser = !isReply && !headings.isEmpty

            guard isUser || (!messages.isEmpty && (isReply || !hasReplyControls)) else { continue }
            let fragments = isUser ? headings : responseText(in: row, allowContainerText: isReply)
            var unique = Set<String>()
            let text = fragments.filter { unique.insert($0).inserted }.joined(separator: "\n")
            guard !text.isEmpty || hasImage else { continue }
            if !isUser, let previous = messages.last, !previous.isUser {
                let combined = [previous.text, text].filter { !$0.isEmpty }.joined(separator: "\n")
                messages[messages.count - 1] = GeminiMessage(
                    id: previous.id, isUser: false, text: combined, hasImage: previous.hasImage || hasImage,
                    hasFinalReplyControls: previous.hasFinalReplyControls || hasFinalReplyControls
                )
            } else {
                messages.append(GeminiMessage(id: "desktop-\(index)", isUser: isUser, text: text,
                                              hasImage: hasImage, hasFinalReplyControls: hasFinalReplyControls))
            }
        }
        return messages
    }

    private static func flatten(_ node: Node) -> [Node] {
        [node] + node.children.flatMap(flatten)
    }

    private static func responseText(in node: Node, allowContainerText: Bool) -> [String] {
        if node.isGeneratedImage { return node.content.map { [$0] } ?? [] }
        if ["AXButton", "AXMenuButton", "AXImage", "AXToolbar", "AXScrollArea"].contains(node.role) { return [] }
        let children = node.children.flatMap { responseText(in: $0, allowContainerText: allowContainerText) }
        if !children.isEmpty { return children }
        let textRole = ["AXStaticText", "AXTextArea", "AXTextField", "AXHeading"].contains(node.role)
        if (textRole || (allowContainerText && node.role == "AXGroup")), let content = node.content {
            return [content]
        }
        return []
    }

    private static func descendants(of node: Node, withRole role: String, skipping blockedRole: String? = nil) -> [Node] {
        node.children.flatMap { child -> [Node] in
            if child.role == role { return [child] }
            if child.role == blockedRole { return [] }
            return descendants(of: child, withRole: role, skipping: blockedRole)
        }
    }

    private static func readNode(_ element: AXUIElement, depth: Int, remaining: inout Int, deadline: TimeInterval) -> Node {
        guard depth < 28, remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else { return Node(role: "") }
        remaining -= 1
        let role = DesktopChatAccessibility.attribute(element, kAXRoleAttribute) as? String ?? ""
        let identifier = role == "AXButton" ? DesktopChatAccessibility.attribute(element, kAXIdentifierAttribute) as? String : nil
        var node = Node(role: role, identifier: identifier)
        if node.isGeneratedImage || ["AXHeading", "AXStaticText", "AXTextArea", "AXTextField", "AXGroup"].contains(role) {
            node.text = accessibleText(element, preferDescription: node.isGeneratedImage)
        }
        if ["AXButton", "AXHeading", "AXStaticText", "AXTextArea", "AXTextField"].contains(role), node.content != nil || role == "AXButton" {
            return node
        }
        let elements = DesktopChatAccessibility.attribute(element, kAXChildrenAttribute) as? [AXUIElement]
            ?? DesktopChatAccessibility.attribute(element, kAXVisibleChildrenAttribute) as? [AXUIElement] ?? []
        var children: [Node] = []
        for child in elements {
            guard remaining > 0, ProcessInfo.processInfo.systemUptime < deadline else { break }
            children.append(readNode(child, depth: depth + 1, remaining: &remaining, deadline: deadline))
        }
        node.children = children
        return node
    }

    static func accessibleText(_ element: AXUIElement, preferDescription: Bool = false) -> String? {
        let attributes = preferDescription ? [kAXDescriptionAttribute, kAXValueAttribute, kAXTitleAttribute]
            : [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute]
        for attribute in attributes {
            let raw = DesktopChatAccessibility.attribute(element, attribute)
            let text = (raw as? String) ?? (raw as? NSAttributedString)?.string
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
        }
        return nil
    }
}

enum DesktopChatAccessibility {
    static func frontWindowTitle(pid: Int32) -> String? {
        guard AXIsProcessTrusted(), let window = window(pid: pid, timeout: 0.3) else { return nil }
        return attribute(window, kAXTitleAttribute) as? String
    }

    static func window(pid: Int32, timeout: Float) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        if let value = attribute(app, kAXFocusedWindowAttribute) ?? attribute(app, kAXMainWindowAttribute),
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            return (value as! AXUIElement)
        }
        return (attribute(app, kAXWindowsAttribute) as? [AXUIElement])?.first
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
