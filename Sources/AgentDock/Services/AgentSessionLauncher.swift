import Foundation

enum AgentCLI: String {
    case claude
    case codex
    case gemini

    func arguments(for prompt: String) -> [String] {
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        switch self {
        case .claude, .codex: return ["--", prompt]
        case .gemini: return ["--prompt-interactive=\(prompt)"]
        }
    }
}

struct AgentSessionRequest {
    let cli: AgentCLI
    let directory: String
    let prompt: String
    let useWorktree: Bool
    let branch: String

    struct LaunchError: LocalizedError {
        let message: String
        var errorDescription: String? { message }

        init(_ message: String) { self.message = message }
    }

    func validated() throws -> (directory: String, repository: String?, branch: String?) {
        let path = (directory.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard path.hasPrefix("/") else { throw LaunchError("작업 폴더의 절대 경로를 입력하세요.") }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw LaunchError("작업 폴더를 찾을 수 없습니다.\n\(path)")
        }
        guard useWorktree else { return (path, nil, nil) }

        let root = try SystemCommand.run("/usr/bin/git", ["-C", path, "rev-parse", "--show-toplevel"])
        guard root.status == 0 else {
            throw LaunchError("선택한 폴더에서 Git 저장소를 열 수 없습니다. Git 저장소를 선택하거나 Worktree 옵션을 끄세요.\n\(root.stderr)")
        }
        let name = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        let check = try SystemCommand.run("/usr/bin/git", ["check-ref-format", "--branch", name])
        guard check.status == 0, check.stdout.trimmingCharacters(in: .newlines) == name, !name.isEmpty else {
            throw LaunchError("Git 브랜치 이름을 확인하세요. 예: agent/task-1234")
        }
        return (path, root.stdout.trimmingCharacters(in: .newlines), name)
    }
}

enum AgentSessionLauncher {
    /// Runs the same shell as the Terminal session so GUI and Terminal PATH differences do not hide a CLI.
    static func launch(
        _ request: AgentSessionRequest,
        submitToTerminal: (URL) throws -> Void = openInTerminal,
        startupGrace: TimeInterval = 2
    ) throws {
        let validated = try request.validated()
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("AgentDock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: staging) }

        let script = staging.appendingPathComponent("launch.sh")
        let status = staging.appendingPathComponent("status")
        let error = staging.appendingPathComponent("error")
        let args = request.cli.arguments(for: request.prompt).map(shellQuote).joined(separator: " ")
        var body = """
        status_file=\(shellQuote(status.path))
        error_file=\(shellQuote(error.path))
        report() {
            [ -d "$(dirname "$1")" ] || return 0
            printf '%s\\n' "$2" > "$1.tmp" && /bin/mv -f "$1.tmp" "$1"
        }
        fail() {
            report "$error_file" "$1"
            printf '%s\\n' "$1" >&2
            exit 1
        }
        command -v \(request.cli.rawValue) >/dev/null 2>&1 || fail "\(request.cli.rawValue) 명령을 찾을 수 없습니다. CLI 설치와 Terminal의 PATH를 확인하세요."
        cd \(shellQuote(validated.directory)) || fail "작업 폴더에 들어갈 수 없습니다."

        """
        if let repository = validated.repository, let branch = validated.branch {
            let folderName = "wt-\(branch.replacingOccurrences(of: "/", with: "-"))"
            let destination = URL(filePath: repository).deletingLastPathComponent().appendingPathComponent(folderName)
            body += """

            repo=\(shellQuote(repository))
            branch=\(shellQuote(branch))
            target=\(shellQuote(destination.path))
            if [ -e "$target" ] || [ -L "$target" ]; then
                fail "Worktree 경로가 이미 존재합니다. 다른 브랜치 이름을 사용하세요. $target"
            fi
            if /usr/bin/git -C "$repo" show-ref --verify --quiet "refs/heads/$branch"; then
                details=$(/usr/bin/git -C "$repo" worktree add -- "$target" "$branch" 2>&1) || fail "Worktree를 만들 수 없습니다. $details"
            else
                details=$(/usr/bin/git -C "$repo" worktree add -b "$branch" -- "$target" 2>&1) || fail "Worktree를 만들 수 없습니다. $details"
            fi
            cd "$target" || fail "새 Worktree 폴더에 들어갈 수 없습니다. $target"

            """
        }
        body += """

        [ -d "$(dirname "$status_file")" ] || exit 1
        report "$status_file" "starting"
        \(request.cli.rawValue) \(args)
        result=$?
        if [ "$result" -ne 0 ]; then
            fail "\(request.cli.rawValue) 실행이 종료 코드 ${result}로 실패했습니다. 자세한 내용은 열린 터미널에서 확인하세요."
        fi
        report "$status_file" "finished"
        """
        try Data(body.utf8).write(to: script)
        try submitToTerminal(script)

        let deadline = ProcessInfo.processInfo.systemUptime + 20
        var startedAt: TimeInterval?
        while true {
            if let bytes = try? Data(contentsOf: error) {
                let message = String(decoding: bytes, as: UTF8.self)
                throw AgentSessionRequest.LaunchError(message.trimmingCharacters(in: .newlines))
            }
            let now = ProcessInfo.processInfo.systemUptime
            if let state = try? String(contentsOf: status, encoding: .utf8) {
                if state.trimmingCharacters(in: .newlines) == "finished" { return }
                if startedAt == nil { startedAt = now }
                if let startedAt, now - startedAt >= startupGrace { return }
            } else if startedAt == nil, now >= deadline {
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        throw AgentSessionRequest.LaunchError("터미널에서 시작 확인을 받지 못했습니다. 새 터미널 창에서 진행 상태를 확인하세요.")
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func openInTerminal(_ script: URL) throws {
        let command = "/bin/sh " + shellQuote(script.path)
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = """
        tell application id "com.apple.Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        let result = try SystemCommand.run("/usr/bin/osascript", ["-e", appleScript], timeout: 30)
        guard result.status == 0 else {
            let hint = result.stderr.contains("-1743")
                ? "시스템 설정의 개인정보 보호 및 보안 > 자동화에서 agent-panda가 Terminal을 제어하도록 허용하세요."
                : result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw AgentSessionRequest.LaunchError("터미널을 열 수 없습니다.\n\(hint)")
        }
    }
}
