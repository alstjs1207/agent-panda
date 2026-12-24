import AppKit
import Foundation
import OSLog

struct BrowserTabTarget: Hashable, Sendable {
    let browserID: String
    let browserName: String
    let windowID: String
    let tabID: String?
    let position: Int
    let url: String
    var isSelected = false

    var identity: String {
        if let tabID { return "\(browserID):tab:\(tabID)" }
        return "\(browserID):window:\(windowID):position:\(position):\(url)"
    }
}

enum BrowserTabs {
    private static let logger = Logger(subsystem: "com.msyu.AgentDock", category: "BrowserTabs")

    struct Browser: Sendable {
        let id: String
        let name: String
        var isSafari: Bool { id == "com.apple.Safari" }
    }

    struct Snapshot {
        let tabs: [AgentProcess]
        let unavailable: [String]
    }

    static let supported = [
        Browser(id: "com.google.Chrome", name: "Chrome"),
        Browser(id: "com.google.Chrome.canary", name: "Chrome Canary"),
        Browser(id: "com.apple.Safari", name: "Safari"),
        Browser(id: "company.thebrowser.Browser", name: "Arc"),
        Browser(id: "com.brave.Browser", name: "Brave"),
        Browser(id: "com.microsoft.edgemac", name: "Edge"),
        Browser(id: "com.vivaldi.Vivaldi", name: "Vivaldi"),
        Browser(id: "company.thebrowser.dia", name: "Dia"),
        Browser(id: "ai.perplexity.comet", name: "Comet"),
        Browser(id: "com.naver.Whale", name: "Whale")
    ]

    static func scan(runningBundleIDs: Set<String>, run: (String) throws -> SystemCommand.Result = execute) -> Snapshot {
        var processes: [AgentProcess] = []
        var errors: [String] = []
        for browser in supported where runningBundleIDs.contains(browser.id.lowercased()) {
            do {
                let result = try run(scanScript(for: browser))
                guard result.status == 0 else {
                    let denied = result.stderr.contains("-1743") || result.stderr.contains("-10004")
                    errors.append(denied ? "\(browser.name) 자동화 권한 필요" : "\(browser.name) 탭 읽기 실패")
                    logger.info("Browser scan failed for \(browser.id, privacy: .public), permission denied: \(denied), exit: \(result.status)")
                    continue
                }
                let tabs = parse(result.stdout, browser: browser)
                if let statistics = result.stdout.split(separator: "\u{1e}", maxSplits: 1).first,
                   statistics.hasPrefix("SCAN:"), statistics.dropFirst(5).allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ":") }) {
                    logger.info("Browser \(browser.id, privacy: .public) windows:checked:unreadable \(statistics.dropFirst(5), privacy: .public), conversations: \(tabs.count)")
                }
                processes += tabs
            } catch {
                errors.append("\(browser.name) 탭 응답 시간 초과")
                logger.info("Browser scan timed out for \(browser.id, privacy: .public)")
            }
        }
        return Snapshot(tabs: processes, unavailable: errors)
    }

    static func focus(_ target: BrowserTabTarget, run: (String) throws -> SystemCommand.Result = execute) throws {
        guard let browser = supported.first(where: { $0.id == target.browserID }) else {
            throw ChatNavigationFailure("이 브라우저의 탭 이동은 지원되지 않습니다.")
        }
        let result = try run(focusScript(for: target, browser: browser))
        guard result.status == 0 else {
            if result.stderr.contains("-1743") || result.stderr.contains("-10004") {
                throw ChatNavigationFailure("\(browser.name) 탭을 전환하려면 시스템 설정의 자동화에서 agent-panda를 허용하세요.")
            }
            throw ChatNavigationFailure("\(browser.name)에서 탭을 확인하지 못했습니다.")
        }
        guard result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "FOUND" else {
            throw ChatNavigationFailure("선택한 탭이 닫혔거나 다른 대화로 바뀌었습니다. 목록을 새로고침해 주세요.")
        }
    }

    static func browserVendor(for address: String) -> AgentVendor? {
        guard let url = URLComponents(string: address), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased() else { return nil }
        var path = url.path.split(separator: "/").map(String.init)
        func validToken(_ value: String, minimum: Int = 8) -> Bool {
            value.count >= minimum && value.count <= 180 && value.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
            }
        }
        func lastAfter(_ prefixes: [String]) -> String? {
            guard path.count == prefixes.count + 1, path.dropLast().elementsEqual(prefixes) else { return nil }
            return path.last
        }
        switch host {
        case "gemini.google.com":
            if path.count >= 3, path[0] == "u", path[1].allSatisfy(\.isNumber) { path.removeFirst(2) }
            if let id = lastAfter(["app"]), id.count >= 12, id.allSatisfy(\.isHexDigit) { return .gemini }
            return lastAfter(["share"]).map { validToken($0) } == true ? .gemini : nil
        case "aistudio.google.com":
            let prompt = lastAfter(["prompts"]) ?? lastAfter(["app", "prompts"])
            return prompt.map { validToken($0) && !["new_chat", "new_prompt"].contains($0) } == true ? .gemini : nil
        case "claude.ai":
            let id = lastAfter(["chat"]) ?? lastAfter(["share"])
            return id.flatMap(UUID.init(uuidString:)) != nil ? .claude : nil
        case "chatgpt.com", "chat.openai.com":
            if let task = lastAfter(["codex", "tasks"]), validToken(task) { return .codex }
            let id = lastAfter(["c"]) ?? lastAfter(["share"]) ??
                (path.count == 4 && path[0] == "g" && path[2] == "c" ? path[3] : nil)
            return id.flatMap(UUID.init(uuidString:)) != nil ? .chatgpt : nil
        case "perplexity.ai", "www.perplexity.ai":
            guard let id = lastAfter(["search"]), validToken(id, minimum: 12) else { return nil }
            return .other
        default: return nil
        }
    }

    static func parse(_ content: String, browser: Browser) -> [AgentProcess] {
        var seen = Set<String>()
        return content.split(separator: "\u{1e}").compactMap { record in
            let fields = record.split(separator: "\u{1f}", maxSplits: 5, omittingEmptySubsequences: false)
            guard fields.count == 6, !fields[0].isEmpty, let position = Int(fields[2]), position > 0 else { return nil }
            let url = String(fields[4])
            guard let vendor = browserVendor(for: url) else { return nil }
            let target = BrowserTabTarget(
                browserID: browser.id, browserName: browser.name, windowID: String(fields[0]),
                tabID: fields[1].isEmpty ? nil : String(fields[1]), position: position, url: url, isSelected: fields[3] == "true"
            )
            guard (browser.isSafari || target.tabID != nil), seen.insert(target.identity).inserted else { return nil }
            let title = ChatTurnPreview.snippet(String(fields[5]), limit: 110)
            return AgentProcess(
                id: "browser:\(target.identity)", pid: 0, name: "\(vendor.rawValue) 웹 채팅",
                vendor: vendor, sourceKind: .browserTab, sourceBadge: "\(browser.name) 탭",
                activityState: .unknown, cpuPercent: 0, memoryMB: 0, elapsedTime: "웹", commandLine: url,
                bundleIdentifier: browser.id, workingDirectory: nil, browserName: browser.name, tabURL: url,
                chatTopic: title, browserTarget: target
            )
        }
    }

    static func scanScript(for browser: Browser) -> String {
        let title = browser.isSafari ? "name of t" : "title of t"
        let tabID = browser.isSafari ? "\"\"" : "(id of t as text)"
        let selected = browser.isSafari ? "(index of current tab of w)" : "(active tab index of w)"
        let allowed = [
            "gemini.google.com", "aistudio.google.com", "claude.ai", "chatgpt.com",
            "chat.openai.com", "perplexity.ai", "www.perplexity.ai"
        ].map { "u starts with \(quoted("https://\($0)/"))" }.joined(separator: " or ")
        return """
        set fs to (character id 31)
        set rs to (character id 30)
        set out to ""
        set checkedCount to 0
        set unreadableCount to 0
        with timeout of 3 seconds
            tell application id "\(browser.id)"
                set windowCount to count of windows
                if windowCount = 0 then return "SCAN:0:0:0" & rs
                set frontID to (id of window 1) as text
                repeat with w in every window
                    try
                        set wid to (id of w) as text
                        set selectedIndex to \(selected)
                        set tabAddresses to URL of every tab of w
                        repeat with i from 1 to count of tabAddresses
                            set checkedCount to checkedCount + 1
                            set u to contents of item i of tabAddresses
                            if u is not missing value and (\(allowed)) then
                                try
                                    set t to tab i of w
                                    set tabTitle to ""
                                    try
                                        set tabTitle to (\(title)) as text
                                    end try
                                    set isSelected to ((wid = frontID) and (i = selectedIndex))
                                    set out to out & wid & fs & \(tabID) & fs & i & fs & isSelected & fs & u & fs & tabTitle & rs
                                on error
                                    set unreadableCount to unreadableCount + 1
                                end try
                            end if
                        end repeat
                    on error
                        set unreadableCount to unreadableCount + 1
                    end try
                end repeat
            end tell
        end timeout
        return "SCAN:" & windowCount & ":" & checkedCount & ":" & unreadableCount & rs & out
        """
    }

    static func focusScript(for target: BrowserTabTarget, browser: Browser) -> String {
        let exactTab = target.tabID.map { "if (id of t as text) is \(quoted($0)) then" }
            ?? "if (id of w as text) is \(quoted(target.windowID)) and i = \(target.position) then"
        let switchTab = browser.isSafari ? "set current tab of w to t" : "set active tab index of w to i"
        return """
        with timeout of 3 seconds
            tell application id "\(browser.id)"
                repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        \(exactTab)
                            considering case, diacriticals, hyphens, punctuation and white space
                                if (URL of t) is \(quoted(target.url)) then
                                    \(switchTab)
                                    set index of w to 1
                                    activate
                                    return "FOUND"
                                end if
                            end considering
                        end if
                    end repeat
                end repeat
            end tell
        end timeout
        return "NOT_FOUND"
        """
    }

    static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func execute(_ script: String) throws -> SystemCommand.Result {
        try SystemCommand.run("/usr/bin/osascript", ["-e", script], timeout: 5)
    }
}
