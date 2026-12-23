import Foundation

struct WidgetReplyObserver {
    private let startedAt: Date
    private var lastCompletion: [AgentVendor: Date] = [:]
    private var gemini: GeminiObservation?

    private struct GeminiObservation {
        let pid: Int32
        let title: String
        let question: GeminiMessage
        let completed: Bool
        let generating: Bool
    }

    init(startedAt: Date = Date()) {
        self.startedAt = startedAt
    }

    mutating func completedDesktopReplies(in sessions: [DetectedLocalSession]) -> Set<AgentVendor> {
        var changed: Set<AgentVendor> = []
        for vendor in [AgentVendor.claude, .codex] {
            let latest = sessions.lazy.filter { $0.vendor == vendor && $0.isDesktopRecording }
                .compactMap(\.latestReplyCompletedAt).max()
            guard let latest, latest > (lastCompletion[vendor] ?? startedAt) else { continue }
            lastCompletion[vendor] = latest
            changed.insert(vendor)
        }
        return changed
    }

    mutating func geminiReplyCompleted(_ snapshot: GeminiDesktopChat.Snapshot, pid: Int32, title: String) -> Bool {
        guard let question = snapshot.messages.last(where: \.isUser) else { return false }
        let current = GeminiObservation(pid: pid, title: title, question: question, completed: snapshot.latestReplyIsComplete,
                                        generating: snapshot.isGenerating)
        let previous = gemini
        gemini = current
        guard current.completed, let previous, previous.pid == pid else { return false }

        if previous.question == current.question {
            return !previous.completed && (previous.title == title || previous.generating)
        }

        // A fast reply may finish between polls. The preceding question must still be in the same transcript.
        return previous.title == title && snapshot.messages.dropLast().contains(previous.question)
    }

    mutating func resetGemini() {
        gemini = nil
    }

    static func vendor(for app: ManagedApp) -> AgentVendor? {
        if app.launchKind == .webApp {
            guard let url = AppLaunchKind.webURL(for: app.target), url.host == "gemini.google.com",
                  ["", "/", "/app"].contains(url.path) else { return nil }
            return .gemini
        }
        guard app.launchKind == .macApp else { return nil }
        let names = [app.target, app.appPath.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "", app.name]
            .map { $0.lowercased() }
        if names.contains(GeminiDesktopChat.bundleID.lowercased()) || names.contains("gemini") { return .gemini }
        if names.contains(ClaudeDesktopSessions.bundleID) || names.contains("claude") { return .claude }
        if names.contains("com.openai.codex") || names.contains("codex") { return .codex }
        return nil
    }
}
