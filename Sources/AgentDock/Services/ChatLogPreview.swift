import Foundation

struct ChatTurnPreview: Hashable, Sendable {
    var question: String?
    var answer: String?
    var answerHasImage = false

    var isEmpty: Bool { question == nil && answer == nil && !answerHasImage }

    static func lastTurn(in messages: [GeminiMessage]) -> ChatTurnPreview {
        let lastQuestion = messages.lastIndex(where: \.isUser)
        let responses = lastQuestion.map { messages.dropFirst($0 + 1) } ?? messages[...]
        let reply = responses.last(where: { !$0.isUser })
        return ChatTurnPreview(
            question: lastQuestion.flatMap { snippet(messages[$0].text) },
            answer: snippet(reply?.text),
            answerHasImage: reply?.hasImage == true
        )
    }

    static func snippet(_ raw: String?, limit: Int = 210) -> String? {
        guard let raw else { return nil }
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let ignored = [
            "<environment_context", "<instructions", "<system", "<user_instructions", "<permissions",
            "<collaboration_mode", "<skills_instructions", "<app-context", "<turn_aborted", "<user_action",
            "<context", "<session_context", "<guardian_tool_descriptions", "<send_user_message_question_reply",
            "<local-command", "<command-name", "# agents.md", "agents.md instructions", "user instructions:", "[system"
        ]
        guard !text.isEmpty, !ignored.contains(where: text.lowercased().hasPrefix) else { return nil }
        return text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}

struct ChatLogPreview {
    var title: String?
    var firstQuestion: String?
    var turn = ChatTurnPreview()
    var directory: String?
    var sessionID: String?
    var isSubagent = false
    var isDesktopRecording = false
    var isOrcaRecording = false
    var latestReplyCompletedAt: Date?
    var activity = SessionActivity()

    static func read(_ file: URL, vendor: AgentVendor) -> ChatLogPreview {
        SessionLogReader.read(file, vendor: vendor)
    }

    mutating func consume(_ lines: [Data], vendor: AgentVendor) {
        for line in lines {
            guard let record = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let type = record["type"] as? String else { continue }
            if vendor == .codex {
                guard let payload = record["payload"] as? [String: Any] else { continue }
                if type == "session_meta" {
                    directory = payload["cwd"] as? String
                    sessionID = (payload["id"] ?? payload["session_id"]) as? String
                    isSubagent = payload["parent_thread_id"] is String
                        || (payload["source"] as? [String: Any])?["subagent"] != nil
                        || payload["thread_source"] as? String == "guardian_review"
                    let originator = (payload["originator"] as? String)?.lowercased()
                    isDesktopRecording = originator == "codex desktop"
                    isOrcaRecording = originator == "orca_desktop"
                } else if type == "response_item", payload["type"] as? String == "message" {
                    recordMessage(role: payload["role"] as? String, body: payload["content"], phase: payload["phase"] as? String)
                } else if type == "event_msg" {
                    consumeCodexActivity(payload, timestamp: record["timestamp"])
                    switch payload["type"] as? String {
                    case "user_message": recordMessage(role: "user", body: payload["message"])
                    case "agent_message": recordMessage(role: "assistant", body: payload["message"], phase: payload["phase"] as? String)
                    case "task_complete":
                        if let turnID = payload["turn_id"] as? String,
                           (payload["root_turn_id"] as? String).map({ $0 == turnID }) != false,
                           ChatTurnPreview.snippet(payload["last_agent_message"] as? String) != nil {
                            recordCompletion(rfc3339: record["timestamp"] as? String)
                        }
                    default: break
                    }
                }
            } else if vendor == .claude {
                guard record["isSidechain"] as? Bool != true else { continue }
                if record["entrypoint"] as? String == "claude-desktop" { isDesktopRecording = true }
                consumeClaudeActivity(record)
                directory = directory ?? record["cwd"] as? String
                sessionID = sessionID ?? record["sessionId"] as? String
                if type == "custom-title" {
                    title = ChatTurnPreview.snippet(record["customTitle"] as? String, limit: 100) ?? title
                } else if type == "summary", title == nil {
                    title = ChatTurnPreview.snippet(record["summary"] as? String, limit: 100)
                } else if ["user", "assistant"].contains(type), record["isMeta"] as? Bool != true,
                          record["isApiErrorMessage"] as? Bool != true,
                          let message = record["message"] as? [String: Any] {
                    recordMessage(role: type, body: message["content"])
                    if type == "assistant", let stop = message["stop_reason"] as? String,
                       ["end_turn", "stop_sequence"].contains(stop),
                       (message["content"] as? [[String: Any]])?.contains(where: {
                           $0["type"] as? String == "text" && ChatTurnPreview.snippet($0["text"] as? String) != nil
                       }) == true {
                        recordCompletion(rfc3339: record["timestamp"] as? String)
                    }
                }
            }
        }
    }

    private mutating func consumeCodexActivity(_ payload: [String: Any], timestamp: Any?) {
        guard let kind = payload["type"] as? String else { return }
        let turn = payload["turn_id"] as? String
        if let root = payload["root_turn_id"] as? String, let turn, root != turn { return }
        let date = SessionActivity.date(timestamp)
        switch kind {
        case "task_started":
            activity.record(.working, at: date, turnID: turn, startsTurn: true)
        case "task_complete":
            activity.record(.completed, at: date, turnID: turn)
        case "turn_aborted":
            activity.record(.interrupted, at: date, turnID: turn)
        case "turn_failed":
            activity.record(.failed, at: date, turnID: turn)
        default: break
        }
    }

    private mutating func consumeClaudeActivity(_ record: [String: Any]) {
        guard record["isMeta"] as? Bool != true else { return }
        let date = SessionActivity.date(record["timestamp"])
        let type = record["type"] as? String
        if record["isApiErrorMessage"] as? Bool == true {
            activity.record(.failed, at: date)
            return
        }
        if type == "system" {
            switch record["subtype"] as? String {
            case "permission_request": activity.record(.waiting, at: date)
            case "turn_aborted": activity.record(.interrupted, at: date)
            default: break
            }
            return
        }
        guard let message = record["message"] as? [String: Any] else { return }
        if type == "user" {
            let blocks = message["content"] as? [[String: Any]]
            let text = (message["content"] as? String)
                ?? blocks?.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: " ")
            if text?.hasPrefix("[Request interrupted by user") == true {
                activity.record(.interrupted, at: date)
            } else if blocks?.contains(where: { $0["type"] as? String == "tool_result" }) == true {
                // Tool results continue the same turn, rather than starting another user request.
                activity.record(.working, at: date)
            } else if ChatTurnPreview.snippet(text) != nil {
                let turn = (record["promptId"] ?? record["turnPromptId"] ?? record["uuid"]) as? String
                activity.record(.working, at: date, turnID: turn, startsTurn: true)
            }
        } else if type == "assistant" {
            switch message["stop_reason"] as? String {
            case "end_turn", "stop_sequence": activity.record(.completed, at: date)
            case "tool_use", "pause_turn": activity.record(.working, at: date)
            case "max_tokens", "model_context_window_exceeded": activity.record(.interrupted, at: date)
            case "refusal": activity.record(.failed, at: date)
            default: break
            }
        }
    }

    private mutating func recordCompletion(rfc3339: String?) {
        guard let rfc3339, let completed = (try? Date(rfc3339, strategy: .iso8601.time(includingFractionalSeconds: true)))
            ?? (try? Date(rfc3339, strategy: .iso8601)) else { return }
        if completed > (latestReplyCompletedAt ?? .distantPast) { latestReplyCompletedAt = completed }
    }

    private mutating func recordMessage(role: String?, body: Any?, phase: String? = nil) {
        guard role == "user" || role == "assistant", phase != "commentary" else { return }
        let raw: String?
        if let items = body as? [[String: Any]] {
            let allowed: Set<String> = ["text", "input_text", "output_text"]
            raw = items.compactMap { item in
                guard let type = item["type"] as? String, allowed.contains(type) else { return nil }
                return item["text"] as? String
            }.joined(separator: "\n")
        } else {
            raw = body as? String
        }
        guard let text = ChatTurnPreview.snippet(raw) else { return }
        if role == "user" {
            firstQuestion = firstQuestion ?? text
            if turn.question != text {
                turn = ChatTurnPreview(question: text)
            }
        } else {
            turn.answer = text
        }
    }

    static func codexTitles(at file: URL) -> [String: String] {
        guard let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else { return [:] }
        var titles: [String: String] = [:]
        for line in bytes.split(separator: 10) {
            guard let record = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let id = record["id"] as? String,
                  let title = ChatTurnPreview.snippet(record["thread_name"] as? String, limit: 100) else { continue }
            titles[id.lowercased()] = title
        }
        return titles
    }
}

enum ChatActivityLink {
    struct Match {
        let session: DetectedLocalSession
        let isExact: Bool
    }

    static func desktop(vendor: AgentVendor, windowTitle: String?, sessions: [DetectedLocalSession]) -> Match? {
        let recent = sessions.filter { $0.vendor == vendor && !$0.isOrcaRecording && !$0.turn.isEmpty }.sorted {
            if $0.isDesktopRecording != $1.isDesktopRecording { return $0.isDesktopRecording }
            return $0.modifiedAt > $1.modifiedAt
        }
        if let windowTitle {
            let exact = recent.filter { normalized($0.title) == normalized(windowTitle) }
            if exact.count == 1, let session = exact.first {
                return Match(session: session, isExact: true)
            }
        }
        return recent.first.map { Match(session: $0, isExact: false) }
    }

    static func cli(vendor: AgentVendor, commandLine: String, directory: String?, startedAt: Date?,
                    sessions: [DetectedLocalSession], openFiles: Set<String> = []) -> Match? {
        let candidates = sessions.filter { $0.vendor == vendor }
        let arguments = commandLine.split(whereSeparator: \.isWhitespace).prefix { $0 != "--" }
        let optionIDs = arguments.indices.dropFirst().compactMap { index -> UUID? in
            if ["resume", "--resume", "--session-id", "-r"].contains(arguments[index - 1]) {
                return UUID(uuidString: String(arguments[index]))
            }
            let value = arguments[index].split(separator: "=", maxSplits: 1)
            guard value.count == 2, ["--resume", "--session-id"].contains(value[0]) else { return nil }
            return UUID(uuidString: String(value[1]))
        }
        if let session = candidates.first(where: { record in
            record.sessionId.flatMap(UUID.init(uuidString:)).map { optionIDs.contains($0) } == true
        }) {
            return Match(session: session, isExact: true)
        }
        let open = candidates.filter { openFiles.contains($0.id) }
        if open.count == 1, let session = open.first { return Match(session: session, isExact: true) }
        guard let directory else { return nil }
        let path = URL(filePath: directory).standardizedFileURL.resolvingSymlinksInPath().path
        return candidates.filter { record in
            !record.isDesktopRecording && !record.isOrcaRecording && !record.turn.isEmpty
                && URL(filePath: record.path).standardizedFileURL.resolvingSymlinksInPath().path == path
                && startedAt.map { record.modifiedAt >= $0.addingTimeInterval(-5) } != false
        }.max(by: { $0.modifiedAt < $1.modifiedAt }).map { Match(session: $0, isExact: false) }
    }

    private static func normalized(_ title: String) -> String {
        title.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
}
