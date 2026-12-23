import Foundation

enum ClaudeDesktopSessions {
    static let bundleID = "com.anthropic.claudefordesktop"

    private struct Record: Decodable {
        let sessionId: String
        let cliSessionId: UUID
    }

    static func link(for sessionID: String?, in directory: URL = metadataDirectory) throws -> URL {
        guard let sessionID, let cliID = UUID(uuidString: sessionID) else {
            throw ChatNavigationFailure("Claude Code 기록의 세션 ID를 확인할 수 없습니다.")
        }

        // Claude Desktop keeps one metadata file per local session, under its account and workspace IDs.
        let manager = FileManager.default
        let accounts = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var candidates = Set<String>()
        for account in accounts ?? [] {
            let workspaces = try? manager.contentsOfDirectory(at: account, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for workspace in workspaces ?? [] {
                let files = try? manager.contentsOfDirectory(at: workspace, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                for file in files ?? [] where file.pathExtension == "json" && file.lastPathComponent.hasPrefix("local_") {
                    guard let bytes = try? Data(contentsOf: file),
                          let record = try? JSONDecoder().decode(Record.self, from: bytes),
                          record.cliSessionId == cliID,
                          record.sessionId == file.deletingPathExtension().lastPathComponent,
                          UUID(uuidString: String(record.sessionId.dropFirst("local_".count))) != nil else { continue }
                    candidates.insert(record.sessionId)
                }
            }
        }

        guard candidates.count <= 1 else {
            throw ChatNavigationFailure("같은 Claude Code 기록이 여러 데스크톱 대화에 연결되어 하나를 선택할 수 없습니다.")
        }
        guard let desktopID = candidates.first, let url = URL(string: "claude://claude.ai/epitaxy/\(desktopID)") else {
            throw ChatNavigationFailure("Claude 데스크톱에서 이 Code 기록과 연결된 대화 ID를 찾지 못했습니다.")
        }
        return url
    }

    private static var metadataDirectory: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions", isDirectory: true)
    }
}
