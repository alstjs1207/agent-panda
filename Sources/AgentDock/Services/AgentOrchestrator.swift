import AppKit
import Foundation

struct GitRepoStatus: Hashable {
    let branch: String
    let dirtyCount: Int
    let changedFiles: [String]
}

struct AgentUsageMetrics: Hashable {
    var totalTokens: Int = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var sessionCount: Int = 0
}

struct AgentQuotaUsage: Hashable {
    let vendor: AgentVendor
    let windowLabel: String      // "주간 한도" | "5시간 한도"
    let shortWindow: String      // "주간" | "5시간"
    let usedPercent: Int         // 0...100
    let resetDate: Date?
    let isFiveHourWindow: Bool
    let isOfficialQuota: Bool
    var isStale = false
    var providerResetText: String?
    var weeklyUsedPercent: Int?
    var weeklyResetText: String?

    var percentLabel: String { isOfficialQuota ? "\(usedPercent)%" : "—" }
    var statusLabel: String {
        if !isOfficialQuota { return "확인 불가" }
        return isStale ? "마지막 확인값" : resetLabel
    }

    var remainingPercent: Int { max(0, 100 - usedPercent) }

    var resetLabel: String {
        if vendor == .gemini { return providerResetText ?? "초기화 일정 확인 중" }
        guard let reset = resetDate else {
            return isFiveHourWindow ? "최근 5시간 사용 없음" : "리셋 일정 대기"
        }
        let now = Date()
        if isFiveHourWindow {
            let diff = Int(reset.timeIntervalSince(now))
            if diff <= 0 { return "곧 리셋" }
            let hours = diff / 3600
            let mins = (diff % 3600) / 60
            let tf = DateFormatter()
            tf.locale = Locale(identifier: "ko_KR")
            tf.dateFormat = "HH:mm"
            let timeStr = tf.string(from: reset)
            if hours > 0 {
                return "\(hours)시간 \(mins)분 후 리셋 (\(timeStr))"
            }
            return "\(max(1, mins))분 후 리셋 (\(timeStr))"
        } else {
            let df = DateFormatter()
            df.locale = Locale(identifier: "ko_KR")
            df.dateFormat = "M/d (E) HH:mm"
            return "\(df.string(from: reset)) 리셋"
        }
    }

    var shortResetLabel: String {
        if !isOfficialQuota { return "확인 불가" }
        if isStale { return "마지막 확인값" }
        if vendor == .gemini { return providerResetText ?? "초기화 일정 확인 중" }
        guard let reset = resetDate else {
            return isFiveHourWindow ? "여유" : "-"
        }
        let now = Date()
        if isFiveHourWindow {
            let diff = Int(reset.timeIntervalSince(now))
            if diff <= 0 { return "곧 리셋" }
            let hours = diff / 3600
            let mins = (diff % 3600) / 60
            return hours > 0 ? "\(hours)h \(mins)m 후" : "\(max(1, mins))m 후"
        } else {
            let df = DateFormatter()
            df.locale = Locale(identifier: "ko_KR")
            df.dateFormat = "M/d"
            return "\(df.string(from: reset)) 리셋"
        }
    }
}

enum AgentOrchestrator {
    private static let cacheLock = NSLock()
    private static var gitCache: [String: (status: GitRepoStatus?, timestamp: Date)] = [:]
    private static var usageCacheByDays: [Int: (metrics: [AgentVendor: AgentUsageMetrics], timestamp: Date)] = [:]
    private static var quotaCache: (quotas: [AgentVendor: AgentQuotaUsage], timestamp: Date)? = nil

    /// Reads real Git branch & modified file count for a CLI agent's working directory (15s cached).
    static func gitStatus(at directory: String) -> GitRepoStatus? {
        let now = Date()
        cacheLock.lock()
        if let cached = gitCache[directory], now.timeIntervalSince(cached.timestamp) < 15.0 {
            cacheLock.unlock()
            return cached.status
        }
        cacheLock.unlock()

        let fm = FileManager.default
        guard fm.fileExists(atPath: directory) else { return nil }
        guard let branch = runGit(["-C", directory, "rev-parse", "--abbrev-ref", "HEAD"])?.trimmingCharacters(in: .whitespacesAndNewlines),
              !branch.isEmpty else {
            cacheLock.lock(); gitCache[directory] = (nil, now); cacheLock.unlock()
            return nil
        }
        let porcelain = runGit(["-C", directory, "status", "--porcelain"]) ?? ""
        let lines = porcelain.split(separator: "\n").map { String($0) }
        let result = GitRepoStatus(branch: branch, dirtyCount: lines.count, changedFiles: Array(lines.prefix(20)))
        cacheLock.lock(); gitCache[directory] = (result, now); cacheLock.unlock()
        return result
    }

    /// Resumes an exact local CLI chat session (Claude / Codex / Gemini) in Terminal at its working directory.
    static func resumeLocalSession(_ session: DetectedLocalSession) {
        guard session.canResumeCLI else { return }
        let dir = session.path
        let safeDir = dir.replacingOccurrences(of: "'", with: "'\\''")
        let sid = (session.sessionId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let safeSid = sid.replacingOccurrences(of: "'", with: "'\\''")

        let resumeCmd: String
        switch session.vendor {
        case .claude:
            resumeCmd = "claude --resume '\(safeSid)'"
        case .codex:
            resumeCmd = "codex resume '\(safeSid)'"
        case .gemini:
            resumeCmd = "gemini --resume '\(safeSid)'"
        default:
            resumeCmd = "echo '지원되지 않는 CLI 세션'"
        }

        let shellCmd = "cd '\(safeDir)' && \(resumeCmd)"
        let escapedForAS = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script = """
        tell application "Terminal"
            activate
            do script "\(escapedForAS)"
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }

    /// Tiles two macOS apps 50:50 side-by-side on the main screen via AppleScript System Events.
    static func tileSideBySide(leftAppName: String, rightAppName: String) {
        guard let frame = NSScreen.main?.visibleFrame else { return }
        let halfW = Int(frame.width / 2.0)
        let fullH = Int(frame.height)
        let originX = Int(frame.origin.x)
        let originY = Int(frame.origin.y)

        let script = """
        tell application "\(leftAppName)" to activate
        tell application "\(rightAppName)" to activate
        delay 0.15
        tell application "System Events"
            if exists process "\(leftAppName)" then
                tell process "\(leftAppName)"
                    if (count of windows) > 0 then
                        set position of window 1 to {\(originX), \(originY)}
                        set size of window 1 to {\(halfW), \(fullH)}
                    end if
                end tell
            end if
            if exists process "\(rightAppName)" then
                tell process "\(rightAppName)"
                    if (count of windows) > 0 then
                        set position of window 1 to {\(originX + halfW), \(originY)}
                        set size of window 1 to {\(halfW), \(fullH)}
                    end if
                end tell
            end if
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }

    /// Parses real local CLI session logs accurately without double-counting cumulative or nested token fields (60s cached).
    static func parseLocalUsageMetrics(days: Int = 7, force: Bool = false) -> [AgentVendor: AgentUsageMetrics] {
        let now = Date()
        cacheLock.lock()
        if !force, let cached = usageCacheByDays[days], now.timeIntervalSince(cached.timestamp) < 60.0 {
            cacheLock.unlock()
            return cached.metrics
        }
        cacheLock.unlock()

        let home = NSHomeDirectory()
        let cutoff = now.addingTimeInterval(TimeInterval(-days * 86400))
        let metrics: [AgentVendor: AgentUsageMetrics] = [
            .claude: parseClaudeUsage(root: "\(home)/.claude/projects", cutoff: cutoff),
            .codex: parseCodexUsage(root: "\(home)/.codex/sessions", cutoff: cutoff),
            .gemini: parseGeminiUsage(root: "\(home)/.gemini/tmp", cutoff: cutoff)
        ]

        cacheLock.lock()
        usageCacheByDays[days] = (metrics, now)
        cacheLock.unlock()
        return metrics
    }

    static func parseLocalTokenUsage(days: Int = 7, force: Bool = false) -> [AgentVendor: Int] {
        parseLocalUsageMetrics(days: days, force: force).mapValues(\.totalTokens)
    }

    /// Parses official provider quota usage % and reset date:
    /// - Claude: Anthropic OAuth Usage API (`https://api.anthropic.com/api/oauth/usage`, seven_day) via Keychain / ~/.claude/.credentials.json
    /// - Codex: Official `rate_limits.secondary` (weekly) from ~/.codex/sessions/**/*.jsonl
    /// Gemini app quota comes from its native Usage limits pane.
    /// Cached for 180s to avoid upstream 429 rate limits; retains last good official value on transient errors.
    static func parseLocalQuotaUsage(force: Bool = false) -> [AgentVendor: AgentQuotaUsage] {
        let now = Date()
        cacheLock.lock()
        let prevQuotas = quotaCache?.quotas
        if !force, let cached = quotaCache, now.timeIntervalSince(cached.timestamp) < 180.0 {
            cacheLock.unlock()
            return cached.quotas
        }
        cacheLock.unlock()

        let home = NSHomeDirectory()

        // 1. Claude: Official OAuth Usage API (seven_day weekly limit)
        let claudeQuota: AgentQuotaUsage = {
            if let official = fetchClaudeOfficialWeeklyQuota(home: home) {
                return AgentQuotaUsage(
                    vendor: .claude,
                    windowLabel: "주간 한도",
                    shortWindow: "주간",
                    usedPercent: official.percent,
                    resetDate: official.resetDate,
                    isFiveHourWindow: false,
                    isOfficialQuota: true
                )
            }
            if var previous = prevQuotas?[.claude], previous.isOfficialQuota {
                previous.isStale = true
                return previous
            }
            return AgentQuotaUsage(
                vendor: .claude,
                windowLabel: "주간 한도",
                shortWindow: "주간",
                usedPercent: 0,
                resetDate: nil,
                isFiveHourWindow: false,
                isOfficialQuota: false
            )
        }()

        // 2. Codex: Live OAuth Usage API (wham/usage) -> fallback to local session JSONL
        let codexQuota: AgentQuotaUsage = {
            if let official = fetchCodexOfficialWeeklyQuota(home: home, now: now) ?? parseCodexOfficialWeeklyLimit(root: "\(home)/.codex/sessions", now: now) {
                return AgentQuotaUsage(
                    vendor: .codex,
                    windowLabel: "주간 한도",
                    shortWindow: "주간",
                    usedPercent: official.percent,
                    resetDate: official.resetDate,
                    isFiveHourWindow: false,
                    isOfficialQuota: true
                )
            }
            if var previous = prevQuotas?[.codex], previous.isOfficialQuota {
                previous.isStale = true
                return previous
            }
            return AgentQuotaUsage(
                vendor: .codex,
                windowLabel: "주간 한도",
                shortWindow: "주간",
                usedPercent: 0,
                resetDate: nil,
                isFiveHourWindow: false,
                isOfficialQuota: false
            )
        }()

        let result: [AgentVendor: AgentQuotaUsage] = [
            .claude: claudeQuota,
            .codex: codexQuota
        ]

        cacheLock.lock()
        quotaCache = (result, now)
        cacheLock.unlock()
        return result
    }

    private static func parseISO8601Date(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: raw) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: raw)
    }

    private final class HTTPResult: @unchecked Sendable {
        private let lock = NSLock()
        private var value: (Data?, Int) = (nil, 0)

        func set(data: Data?, response: URLResponse?) {
            lock.withLock { value = (data, (response as? HTTPURLResponse)?.statusCode ?? 0) }
        }

        func get() -> (Data?, Int) { lock.withLock { value } }
    }

    private static func syncHTTPRequest(_ request: URLRequest, timeout: TimeInterval = 5.0) -> (Data?, Int) {
        var request = request
        request.timeoutInterval = timeout
        let completed = DispatchSemaphore(value: 0)
        let result = HTTPResult()
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            result.set(data: data, response: response)
            completed.signal()
        }
        task.resume()
        guard completed.wait(timeout: .now() + timeout + 1) == .success else {
            task.cancel()
            return (nil, 0)
        }
        return result.get()
    }

    /// Reads Claude Code OAuth accessToken from ~/.claude/.credentials.json or macOS Keychain ("Claude Code-credentials").
    private static func loadClaudeOAuthAccessToken(home: String) -> String? {
        func extractToken(from jsonData: Data) -> String? {
            guard let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else { return nil }
            if let oauth = obj["claudeAiOauth"] as? [String: Any],
               let tok = oauth["accessToken"] as? String, !tok.isEmpty {
                return tok
            }
            if let tok = obj["accessToken"] as? String, !tok.isEmpty { return tok }
            if let tok = obj["access_token"] as? String, !tok.isEmpty { return tok }
            return nil
        }

        let credPath = "\(home)/.claude/.credentials.json"
        if let data = try? Data(contentsOf: URL(fileURLWithPath: credPath)),
           let tok = extractToken(from: data) {
            return tok
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do {
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0,
                  let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  let jsonData = raw.data(using: .utf8) else { return nil }
            return extractToken(from: jsonData)
        } catch {
            return nil
        }
    }

    /// Calls Anthropic's official OAuth Usage API (`seven_day` weekly limit).
    private static func fetchClaudeOfficialWeeklyQuota(home: String) -> (percent: Int, resetDate: Date?)? {
        guard let token = loadClaudeOAuthAccessToken(home: home),
              let url = URL(string: "https://api.anthropic.com/api/oauth/usage") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, status) = syncHTTPRequest(req, timeout: 5.0)
        guard status == 200, let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let bucket = (obj["seven_day"] as? [String: Any])
            ?? (obj["seven_day_sonnet"] as? [String: Any])
            ?? (obj["seven_day_opus"] as? [String: Any])
            ?? (obj["five_hour"] as? [String: Any])
        guard let bucket else { return nil }

        let rawUtil: Double
        if let d = bucket["utilization"] as? Double { rawUtil = d }
        else if let i = bucket["utilization"] as? Int { rawUtil = Double(i) }
        else { return nil }

        let pct = min(100, max(0, Int(round(rawUtil))))
        let resetDate = parseISO8601Date(bucket["resets_at"] as? String)
        return (pct, resetDate)
    }

    /// Extracts an OAuth access_token from JSON data (supports plain JSON and `go-keyring-base64:` encoded payloads).
    /// Loads ChatGPT/Codex OAuth credentials from ~/.codex/auth.json (or $CODEX_HOME/auth.json).
    private static func loadCodexOAuthCredentials(home: String) -> (accessToken: String, refreshToken: String?, accountId: String?)? {
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? "\(home)/.codex"
        let authPath = "\(codexHome)/auth.json"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: authPath)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let tokens = obj["tokens"] as? [String: Any]
        guard let accessToken = (tokens?["access_token"] as? String) ?? (obj["access_token"] as? String),
              !accessToken.isEmpty else { return nil }

        let refreshToken = (tokens?["refresh_token"] as? String) ?? (obj["refresh_token"] as? String)
        var accountId = (tokens?["account_id"] as? String) ?? (obj["account_id"] as? String)

        if (accountId == nil || accountId?.isEmpty == true),
           let idToken = (tokens?["id_token"] as? String) ?? (obj["id_token"] as? String) {
            let parts = idToken.split(separator: ".")
            if parts.count >= 2 {
                var b64 = String(parts[1])
                    .replacingOccurrences(of: "-", with: "+")
                    .replacingOccurrences(of: "_", with: "/")
                while b64.count % 4 != 0 { b64 += "=" }
                if let payloadData = Data(base64Encoded: b64),
                   let jwt = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
                   let authClaim = jwt["https://api.openai.com/auth"] as? [String: Any],
                   let cid = authClaim["chatgpt_account_id"] as? String, !cid.isEmpty {
                    accountId = cid
                }
            }
        }
        return (accessToken, refreshToken, accountId)
    }

    /// Refreshes Codex OAuth access token in-memory without mutating ~/.codex/auth.json.
    private static func refreshCodexAccessToken(refreshToken: String) -> String? {
        guard let url = URL(string: "https://auth.openai.com/oauth/token") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let encoded = refreshToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? refreshToken
        let body = "grant_type=refresh_token&client_id=app_EMoamEEZ73f0CkXaXp7hrann&refresh_token=\(encoded)"
        req.httpBody = body.data(using: .utf8)

        let (data, status) = syncHTTPRequest(req, timeout: 5.0)
        guard status == 200, let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newToken = obj["access_token"] as? String, !newToken.isEmpty else { return nil }
        return newToken
    }

    /// Calls OpenAI Codex's live `wham/usage` endpoint (same source as Codex Desktop / CLI).
    /// Identifies the weekly window via `limit_window_seconds >= 86400` (604800s = 7 days) across both primary and secondary windows.
    private static func fetchCodexOfficialWeeklyQuota(home: String, now: Date) -> (percent: Int, resetDate: Date?)? {
        guard let creds = loadCodexOAuthCredentials(home: home),
              let url = URL(string: "https://chatgpt.com/backend-api/wham/usage") else { return nil }

        func perform(token: String) -> (Data?, Int) {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let acc = creds.accountId, !acc.isEmpty {
                req.setValue(acc, forHTTPHeaderField: "ChatGPT-Account-Id")
            }
            req.setValue("codex_cli_rs", forHTTPHeaderField: "originator")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            return syncHTTPRequest(req, timeout: 5.0)
        }

        var (data, status) = perform(token: creds.accessToken)
        if status == 401, let rt = creds.refreshToken, !rt.isEmpty,
           let refreshed = refreshCodexAccessToken(refreshToken: rt) {
            (data, status) = perform(token: refreshed)
        }

        guard status == 200, let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rl = obj["rate_limit"] as? [String: Any] else { return nil }

        let secondary = rl["secondary_window"] as? [String: Any]
        let primary = rl["primary_window"] as? [String: Any]
        let candidates = [secondary, primary].compactMap { $0 }

        guard let bucket = weeklyCodexBucket(candidates, unit: "limit_window_seconds", duration: 604_800) else { return nil }

        let pctDouble: Double
        if let d = bucket["used_percent"] as? Double { pctDouble = d }
        else if let i = bucket["used_percent"] as? Int { pctDouble = Double(i) }
        else { return nil }

        var resetDate: Date? = nil
        if let resetAt = bucket["reset_at"] as? Double {
            resetDate = Date(timeIntervalSince1970: resetAt)
        } else if let resetAtInt = bucket["reset_at"] as? Int {
            resetDate = Date(timeIntervalSince1970: TimeInterval(resetAtInt))
        } else if let after = bucket["reset_after_seconds"] as? Double {
            resetDate = now.addingTimeInterval(after)
        } else if let afterInt = bucket["reset_after_seconds"] as? Int {
            resetDate = now.addingTimeInterval(TimeInterval(afterInt))
        }

        guard pctDouble.isFinite, resetDate.map({ $0 > now }) ?? true else { return nil }
        return (Int(min(100, max(0, pctDouble)).rounded()), resetDate)
    }

    static func weeklyCodexBucket(_ windows: [[String: Any]], unit: String, duration: Double) -> [String: Any]? {
        windows.first { $0[unit] as? Double == duration }
    }

    private static func parseCodexOfficialWeeklyLimit(root: String, now: Date) -> (percent: Int, resetDate: Date?)? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: root) else { return nil }
        var latestFiles: [(path: String, mod: Date)] = []
        while let rel = enumerator.nextObject() as? String {
            guard rel.hasSuffix(".jsonl") else { continue }
            let full = "\(root)/\(rel)"
            if let attrs = try? fm.attributesOfItem(atPath: full), let mod = attrs[.modificationDate] as? Date {
                latestFiles.append((full, mod))
            }
        }
        latestFiles.sort { $0.mod > $1.mod }

        var fallbackFound: (percent: Int, resetDate: Date?)? = nil
        for item in latestFiles.prefix(12) {
            guard let text = try? String(contentsOfFile: item.path, encoding: .utf8) else { continue }
            var bestMain: (percent: Int, resetDate: Date?)? = nil
            var bestAny: (percent: Int, resetDate: Date?)? = nil
            for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
                guard rawLine.contains("rate_limits") else { continue }
                guard let data = String(rawLine).data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                let payload = obj["payload"] as? [String: Any]
                guard let rl = (payload?["rate_limits"] as? [String: Any]) ?? (obj["rate_limits"] as? [String: Any]) else { continue }

                let limitId = (rl["limit_id"] as? String ?? "").lowercased()
                let isMainCodex = limitId.isEmpty || limitId == "codex"

                let secondary = rl["secondary"] as? [String: Any]
                let primary = rl["primary"] as? [String: Any]
                let candidates = [secondary, primary].compactMap { $0 }
                guard let bucket = weeklyCodexBucket(candidates, unit: "window_minutes", duration: 10_080),
                      let pctDouble = bucket["used_percent"] as? Double, pctDouble.isFinite else { continue }
                var resetDate: Date? = nil
                if let resetsAt = bucket["resets_at"] as? Double {
                    resetDate = Date(timeIntervalSince1970: resetsAt)
                } else if let resetsAtInt = bucket["resets_at"] as? Int {
                    resetDate = Date(timeIntervalSince1970: TimeInterval(resetsAtInt))
                }
                guard let resetDate, resetDate > now else { continue }
                let entry: (Int, Date?) = (Int(min(100, max(0, pctDouble)).rounded()), resetDate)
                if isMainCodex {
                    bestMain = entry
                } else {
                    bestAny = entry
                }
            }
            if let main = bestMain { return main }
            if fallbackFound == nil, let any = bestAny { fallbackFound = any }
        }
        return fallbackFound
    }

    // MARK: - Vendor-Specific Accurate Token Parsers

    /// Claude Code (~/.claude/projects/**/*.jsonl): deduplicates streaming assistant entries by message.id.
    private static func parseClaudeUsage(root: String, cutoff: Date) -> AgentUsageMetrics {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: root) else { return AgentUsageMetrics() }
        var result = AgentUsageMetrics()

        while let rel = enumerator.nextObject() as? String {
            guard rel.hasSuffix(".jsonl") else { continue }
            let full = "\(root)/\(rel)"
            guard let attrs = try? fm.attributesOfItem(atPath: full),
                  let mod = attrs[.modificationDate] as? Date,
                  mod >= cutoff else { continue }
            guard let text = try? String(contentsOfFile: full, encoding: .utf8) else { continue }

            result.sessionCount += 1
            var perMessage: [String: (input: Int, output: Int)] = [:]
            var fallbackIndex = 0

            for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
                guard rawLine.contains("\"usage\"") else { continue }
                guard let data = String(rawLine).data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

                let msg = obj["message"] as? [String: Any]
                guard let usage = (msg?["usage"] as? [String: Any]) ?? (obj["usage"] as? [String: Any]) else { continue }

                let input = (usage["input_tokens"] as? Int ?? 0)
                    + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                    + (usage["cache_read_input_tokens"] as? Int ?? 0)
                let output = usage["output_tokens"] as? Int ?? 0
                guard input > 0 || output > 0 else { continue }

                let msgId: String
                if let id = msg?["id"] as? String, !id.isEmpty {
                    msgId = id
                } else {
                    fallbackIndex += 1
                    msgId = "line_\(fallbackIndex)"
                }

                if let existing = perMessage[msgId] {
                    if (input + output) > (existing.input + existing.output) {
                        perMessage[msgId] = (input, output)
                    }
                } else {
                    perMessage[msgId] = (input, output)
                }
            }

            for entry in perMessage.values {
                result.inputTokens += entry.input
                result.outputTokens += entry.output
                result.totalTokens += (entry.input + entry.output)
            }
        }
        return result
    }

    /// Codex CLI (~/.codex/sessions/**/*.jsonl): total_token_usage is cumulative per session, so take only the final max per file.
    private static func parseCodexUsage(root: String, cutoff: Date) -> AgentUsageMetrics {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: root) else { return AgentUsageMetrics() }
        var result = AgentUsageMetrics()

        while let rel = enumerator.nextObject() as? String {
            guard rel.hasSuffix(".jsonl") else { continue }
            let full = "\(root)/\(rel)"
            guard let attrs = try? fm.attributesOfItem(atPath: full),
                  let mod = attrs[.modificationDate] as? Date,
                  mod >= cutoff else { continue }
            guard let text = try? String(contentsOfFile: full, encoding: .utf8) else { continue }

            result.sessionCount += 1
            var bestTotal = 0
            var bestInput = 0
            var bestOutput = 0

            for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
                guard rawLine.contains("total_token_usage") else { continue }
                guard let data = String(rawLine).data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let payload = obj["payload"] as? [String: Any],
                      let info = payload["info"] as? [String: Any],
                      let totalUsage = info["total_token_usage"] as? [String: Any] else { continue }

                let input = totalUsage["input_tokens"] as? Int ?? 0
                let output = totalUsage["output_tokens"] as? Int ?? 0
                let total = totalUsage["total_tokens"] as? Int ?? (input + output)
                if total >= bestTotal {
                    bestTotal = total
                    bestInput = input
                    bestOutput = output
                }
            }

            result.inputTokens += bestInput
            result.outputTokens += bestOutput
            result.totalTokens += bestTotal
        }
        return result
    }

    /// Gemini CLI (~/.gemini/tmp/**/chats/session-*.json): parses message.tokens { input, output, thoughts, total }.
    private static func parseGeminiUsage(root: String, cutoff: Date) -> AgentUsageMetrics {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: root) else { return AgentUsageMetrics() }
        var result = AgentUsageMetrics()

        while let rel = enumerator.nextObject() as? String {
            let lower = rel.lowercased()
            guard lower.hasSuffix(".json"),
                  (lower.contains("/chats/") || lower.hasPrefix("session-") || lower.contains("/session-")) else { continue }
            let full = "\(root)/\(rel)"
            guard let attrs = try? fm.attributesOfItem(atPath: full),
                  let mod = attrs[.modificationDate] as? Date,
                  mod >= cutoff else { continue }
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: full)),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let messages = obj["messages"] as? [[String: Any]] else { continue }

            result.sessionCount += 1
            for msg in messages {
                guard let tokens = msg["tokens"] as? [String: Any] else { continue }
                let input = tokens["input"] as? Int ?? 0
                let output = (tokens["output"] as? Int ?? 0) + (tokens["thoughts"] as? Int ?? 0)
                let total = tokens["total"] as? Int ?? (input + output)
                result.inputTokens += input
                result.outputTokens += output
                result.totalTokens += total
            }
        }
        return result
    }

    private static func runGit(_ args: [String]) -> String? {
        guard let result = try? SystemCommand.run("/usr/bin/git", args), result.status == 0 else { return nil }
        return result.stdout
    }
}
