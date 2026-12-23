import ApplicationServices
import Foundation

enum GeminiAppUsage {
    static let website = URL(string: "https://gemini.google.com/usage")!
    private static let panelTitles: Set<String> = ["사용량 한도", "Usage limits"]

    static func isUsagePanel(_ title: String?) -> Bool {
        title.map(panelTitles.contains) ?? false
    }

    static func read(pid: Int32) -> AgentQuotaUsage? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        let windows = DesktopChatAccessibility.attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let panel = windows.first(where: {
            isUsagePanel(DesktopChatAccessibility.attribute($0, kAXTitleAttribute) as? String)
        }) else { return nil }

        var stack = [panel]
        var strings: [String] = []
        var visited = 0
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        while let node = stack.popLast(), visited < 180, ProcessInfo.processInfo.systemUptime < deadline {
            visited += 1
            let role = DesktopChatAccessibility.attribute(node, kAXRoleAttribute) as? String
            if ["AXStaticText", "AXHeading", "AXTextArea"].contains(role ?? ""),
               let text = GeminiDesktopChat.accessibleText(node) {
                strings.append(text)
            }
            if let children = DesktopChatAccessibility.attribute(node, kAXChildrenAttribute) as? [AXUIElement] {
                stack.append(contentsOf: children.reversed())
            }
        }
        return parse(strings)
    }

    static func parse(_ strings: [String]) -> AgentQuotaUsage? {
        let text = strings.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let currentLabels = ["현재 사용량", "Current usage", "5-hour limit", "5시간 한도"]
        let weeklyLabels = ["주간 한도", "Weekly limit"]
        let creditsLabels = ["AI 크레딧", "AI credits"]
        guard let current = firstLabel(in: text, labels: currentLabels) else { return nil }
        let afterCurrent = String(text[current.upperBound...])
        guard let weekly = firstLabel(in: afterCurrent, labels: weeklyLabels) else { return nil }
        let shortText = String(afterCurrent[..<weekly.lowerBound])
        let afterWeekly = String(afterCurrent[weekly.upperBound...])
        let weeklyText = firstLabel(in: afterWeekly, labels: creditsLabels).map { String(afterWeekly[..<$0.lowerBound]) } ?? afterWeekly
        guard let short = usage(in: shortText), let week = usage(in: weeklyText) else { return nil }
        return AgentQuotaUsage(
            vendor: .gemini, windowLabel: "5시간 한도", shortWindow: "5시간", usedPercent: short.percent,
            resetDate: nil, isFiveHourWindow: true, isOfficialQuota: true,
            providerResetText: short.reset, weeklyUsedPercent: week.percent, weeklyResetText: week.reset
        )
    }

    private static func firstLabel(in text: String, labels: [String]) -> Range<String.Index>? {
        labels.compactMap { text.range(of: $0, options: .caseInsensitive) }.min { $0.lowerBound < $1.lowerBound }
    }

    private static func usage(in text: String) -> (percent: Int, reset: String?)? {
        let pattern = #"(?i)(?<![\d.,-])(\d{1,3})\s*[%％]\s*(?:사용\s*됨|used\b)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let percentRange = Range(match.range(at: 1), in: text),
              let percent = Int(text[percentRange]), (0...100).contains(percent),
              let usedRange = Range(match.range, in: text) else { return nil }

        let tail = String(text[usedRange.upperBound...])
        let formats = [#"(?:\d{1,2}월\s*\d{1,2}일\s*)?(?:오전|오후)?\s*\d{1,2}:\d{2}\s*에?\s*초기화"#,
                       #"(?i)resets\s+(?:[A-Z]{3,9}\.?\s+\d{1,2}\s+at\s+|at\s+)?\d{1,2}:\d{2}\s*(?:AM|PM)?"#]
        let reset = formats.compactMap { tail.range(of: $0, options: .regularExpression) }
            .first.map { tail[$0].trimmingCharacters(in: .whitespacesAndNewlines) }
        return (percent, reset)
    }
}
