import Foundation

struct GeminiMessage: Identifiable, Equatable, Sendable {
    let id: String
    let isUser: Bool
    let text: String
    var hasImage = false
    var hasFinalReplyControls = false
}

struct GeminiConversation: Sendable {
    var sessionID: String?
    var summary: String?
    var isSubagent = false
    var messages: [GeminiMessage] = []

    var lastPrompt: String? { messages.last(where: \.isUser)?.text }
    var previewTitle: String? { Self.preview(summary ?? lastPrompt) }

    static func preview(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return nil }
        return line.count > 72 ? String(line.prefix(72)) + "…" : line
    }
}

enum GeminiSessionReader {
    static func storageRoot(
        home: URL = URL(filePath: NSHomeDirectory()),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        let override = environment["GEMINI_CLI_HOME"]
        let base = override.flatMap { $0.hasPrefix("/") ? URL(filePath: $0) : nil } ?? home
        return base.appendingPathComponent(".gemini", isDirectory: true)
    }

    static func workDirectory(for file: URL) -> String? {
        let marker = file.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".project_root")
        guard let contents = try? String(contentsOf: marker, encoding: .utf8) else { return nil }
        let path = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.hasPrefix("/") ? path : nil
    }

    static func read(_ file: URL) throws -> GeminiConversation {
        var records = Records()
        if file.pathExtension.lowercased() == "json" {
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            switch try JSONSerialization.jsonObject(with: data) {
            case let record as [String: Any]:
                records.add(record)
            case let messages as [[String: Any]]:
                for message in messages { records.add(message) }
            default:
                throw CocoaError(.fileReadCorruptFile)
            }
        } else {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }

            var pending = Data()
            while let block = try handle.read(upToCount: 64 * 1024), !block.isEmpty {
                pending.append(block)
                var start = pending.startIndex
                while let end = pending[start...].firstIndex(of: 0x0A) {
                    records.addLine(pending[start..<end])
                    start = pending.index(after: end)
                }
                pending.removeSubrange(pending.startIndex..<start)
            }
            records.addLine(pending)
        }
        guard records.decodedRecord else { throw CocoaError(.fileReadCorruptFile) }
        var conversation = records.conversation
        conversation.messages = records.order.compactMap { records.messages[$0] }.compactMap { $0 }
        return conversation
    }

    private struct Records {
        var conversation = GeminiConversation()
        var order: [String] = []
        var messages: [String: GeminiMessage?] = [:]
        var roles: [String: Bool] = [:]
        var decodedRecord = false

        mutating func addLine(_ line: Data) {
            guard let record = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
            add(record)
        }

        mutating func add(_ record: [String: Any]) {
            decodedRecord = true
            if let id = record["$rewindTo"] as? String, let index = order.firstIndex(of: id) {
                remove(Set(order[index...]))
            } else if let fields = record["$set"] as? [String: Any] {
                add(fields)
            } else if let patch = record["$patch"] as? [String: Any] {
                apply(patch)
            } else if let role = (record["type"] ?? record["role"]) as? String {
                let id = record["id"] as? String ?? "message-\(order.count)"
                if !messages.keys.contains(id) { order.append(id) }
                let isUser = ["user", "human"].contains(role)
                let isAssistant = ["gemini", "assistant", "model"].contains(role)
                if isUser || isAssistant {
                    roles[id] = isUser
                    putText(id, isUser: isUser, record: record)
                } else {
                    messages.updateValue(nil, forKey: id)
                }
            } else {
                if let id = record["sessionId"] as? String, !id.isEmpty { conversation.sessionID = id }
                if let kind = record["kind"] as? String { conversation.isSubagent = kind == "subagent" }
                if record.keys.contains("summary") || record.keys.contains("title") {
                    conversation.summary = Self.visibleText(record["summary"] ?? record["title"])
                }
                if let checkpoint = (record["messages"] ?? record["contents"]) as? [[String: Any]] {
                    order.removeAll()
                    messages.removeAll()
                    roles.removeAll()
                    for message in checkpoint { add(message) }
                }
            }
        }

        private mutating func apply(_ patch: [String: Any]) {
            let updates = patch["updates"] as? [[String: Any]] ?? [patch]
            for update in updates {
                if let id = update["id"] as? String, let isUser = roles[id],
                   update["content"] != nil || update["displayContent"] != nil {
                    putText(id, isUser: isUser, record: update)
                }
            }
            if let removed = patch["removeIds"] as? [String] { remove(Set(removed)) }
            if let ordered = patch["orderIds"] as? [String] {
                let orderedIDs = Set(ordered)
                order.removeAll { orderedIDs.contains($0) }
                order.append(contentsOf: ordered.filter { messages.keys.contains($0) })
            }
        }

        private mutating func remove(_ ids: Set<String>) {
            order.removeAll { ids.contains($0) }
            for id in ids {
                messages.removeValue(forKey: id)
                roles.removeValue(forKey: id)
            }
        }

        private mutating func putText(_ id: String, isUser: Bool, record: [String: Any]) {
            let text = Self.visibleText(record["displayContent"])
                ?? Self.visibleText(record["content"] ?? record["parts"] ?? record["text"])
            messages.updateValue(text.map { GeminiMessage(id: id, isUser: isUser, text: $0) }, forKey: id)
        }

        private static func visibleText(_ value: Any?) -> String? {
            if let string = value as? String {
                let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = text.lowercased()
                if lower.hasPrefix("<session_context>") {
                    guard let end = text.range(of: "</session_context>", options: .caseInsensitive)?.upperBound else { return nil }
                    return visibleText(String(text[end...]))
                }
                guard !text.isEmpty, !lower.hasPrefix("<environment_context"), !lower.hasPrefix("<system-reminder") else { return nil }
                return text
            }
            if let parts = value as? [Any] {
                let text = parts.compactMap { visibleText($0) }.joined(separator: "\n")
                return text.isEmpty ? nil : text
            }
            if let part = value as? [String: Any], part["thought"] as? Bool != true {
                return visibleText(part["text"] ?? part["parts"])
            }
            return nil
        }
    }
}
