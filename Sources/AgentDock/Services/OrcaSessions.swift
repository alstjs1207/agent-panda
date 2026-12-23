import Foundation

struct OrcaHost: Equatable, Sendable {
    let pid: Int32
    let bundleIdentifier: String
    var launchedAt: Date? = nil
}

struct OrcaSession: Decodable, Equatable, Sendable {
    let orcaSessionId: String
    let kind: String
    let agent: String
    let state: String?
    let updatedAt: Double?
    let title: String?
    let workspace: String?
    let hostId: String?

    var activityState: AgentActivityState {
        switch state {
        case "working": return .working
        case "waiting": return .waiting
        case "done": return .completed
        case "idle": return .idle
        case "interrupted": return .interrupted
        case "error", "failed": return .failed
        default: return .unknown
        }
    }

    var updatedDate: Date? {
        guard let updatedAt, updatedAt.isFinite, updatedAt > 0 else { return nil }
        return Date(timeIntervalSince1970: updatedAt / 1000)
    }
}

enum OrcaSessionReader {
    static let arguments = ["agent", "list", "--json"]
    static let timeout: TimeInterval = 2.5

    private struct Envelope: Decodable {
        let ok: Bool
        let result: Result?
        struct Result: Decodable {
            let agents: [OrcaSession]
            let truncated: Bool
        }
    }

    static func decode(_ data: Data) throws -> [OrcaSession] {
        let response = try JSONDecoder().decode(Envelope.self, from: data)
        guard response.ok, let result = response.result, !result.truncated else {
            throw ChatNavigationFailure("Orca의 전체 세션 상태를 확인하지 못했습니다.")
        }
        return result.agents.filter {
            $0.agent == "codex" && ["chat", "terminal"].contains($0.kind)
                && ($0.hostId == nil || $0.hostId == "local")
                && UUID(uuidString: $0.orcaSessionId) != nil
        }
    }

    static func resolveExecutable(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let manager = FileManager.default
        let folders = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
            + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        func resolve(_ command: String) -> String? {
            if command.contains("/") {
                return command.hasPrefix("/") && manager.isExecutableFile(atPath: command) ? command : nil
            }
            return folders.map { URL(filePath: $0).appendingPathComponent(command).path }
                .first(where: manager.isExecutableFile(atPath:))
        }
        // An explicit session CLI must never silently fall through to a different Orca build.
        if let selected = environment["ORCA_CLI_COMMAND"], !selected.isEmpty { return resolve(selected) }
        if environment["ORCA_DEV_REPO_ROOT"] != nil { return resolve("orca-dev") }
        if let command = resolve("orca") { return command }
        return ["/Applications/Orca.app/Contents/Resources/bin/orca",
                NSHomeDirectory() + "/Applications/Orca.app/Contents/Resources/bin/orca"]
            .first(where: manager.isExecutableFile(atPath:))
    }

    static func read(executable: String) throws -> [OrcaSession] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = ([URL(filePath: executable).deletingLastPathComponent().path,
            "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"] + [environment["PATH"] ?? ""])
            .joined(separator: ":")
        let result = try SystemCommand.run(executable, arguments, timeout: timeout, environment: environment)
        guard result.status == 0 else {
            throw ChatNavigationFailure("Orca 세션 조회에 연결하지 못했습니다. 잠시 후 다시 확인합니다.")
        }
        return try decode(Data(result.stdout.utf8))
    }
}

struct OrcaPollingSchedule {
    private(set) var inFlight = false
    private(set) var nextPollAt = Date.distantPast
    private var failures = 0

    mutating func begin(now: Date) -> Bool {
        guard !inFlight, now >= nextPollAt else { return false }
        inFlight = true
        nextPollAt = now.addingTimeInterval(5)
        return true
    }

    mutating func finish(succeeded: Bool, now: Date) {
        inFlight = false
        if succeeded {
            failures = 0
        } else {
            failures += 1
            nextPollAt = now.addingTimeInterval(failures == 1 ? 15 : 30)
        }
    }

    mutating func hostStopped() {
        // Keep an outstanding request gated until its callback arrives.
        nextPollAt = .distantPast
        failures = 0
    }
}

struct OrcaSessionStore {
    private var host: OrcaHost?
    private var processesByID: [String: AgentProcess] = [:]

    var processes: [AgentProcess] { processesByID.values.sorted { $0.id < $1.id } }

    mutating func clear() {
        host = nil
        processesByID.removeAll()
    }

    mutating func accept(_ sessions: [OrcaSession], host: OrcaHost, now: Date) {
        if self.host != host { clear(); self.host = host }
        var updated: [String: AgentProcess] = [:]
        for session in sessions {
            let id = "orca:\(session.orcaSessionId)"
            let previous = processesByID[id]
            let state = session.activityState
            // Do not flood the HUD with every historical finished chat from agent list.
            guard state.isLiveWork || previous != nil else { continue }
            guard state != .idle else { continue }
            var activity = previous?.sessionActivity ?? SessionActivity()
            if state.isLiveWork {
                let sourceDate = min(session.updatedDate ?? now, now)
                let changed = previous?.activityState != state || sourceDate > (activity.updatedAt ?? .distantPast)
                if changed {
                    activity = SessionActivity(state: state, updatedAt: sourceDate,
                        startedAt: previous?.activityState.isLiveWork == true ? activity.startedAt : sourceDate)
                }
            } else if previous?.activityState != state {
                activity.state = state
                activity.updatedAt = now
            }
            if state.isTerminal, now.timeIntervalSince(activity.updatedAt ?? .distantPast) > 30 { continue }
            let title = ChatTurnPreview.snippet(session.title, limit: 160)
                ?? ChatTurnPreview.snippet(session.workspace, limit: 160) ?? "Codex 작업"
            updated[id] = AgentProcess(id: id, pid: host.pid, name: "Orca", vendor: .orca,
                sourceKind: .desktopApp, sourceBadge: "Orca · Codex", activityState: state,
                cpuPercent: 0, memoryMB: 0, elapsedTime: "", commandLine: "",
                bundleIdentifier: host.bundleIdentifier, workingDirectory: nil, browserName: nil, tabURL: nil,
                chatTopic: title, projectName: session.workspace, lastActiveAt: activity.updatedAt ?? now,
                sessionActivity: activity, activitySessionKey: id)
        }
        processesByID = updated
    }

    mutating func markUnavailable() {
        for id in Array(processesByID.keys) {
            processesByID[id]?.activityState = .unknown
            processesByID[id]?.sessionActivity.state = .unknown
        }
    }
}
