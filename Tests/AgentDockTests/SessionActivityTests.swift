import Foundation
import Testing
@testable import AgentDock

struct SessionActivityTests {
    @Test func orcaDesktopCodexLogAttachesToOrcaHost() throws {
        let id = "01a2a4fd-c79a-7f73-b2fe-5600564d7871"
        var preview = ChatLogPreview()
        preview.consume([
            try JSONSerialization.data(withJSONObject: ["type": "session_meta", "payload": [
                "id": id, "originator": "orca_desktop", "cwd": "/tmp"
            ]]),
            try event(100, "task_started", "turn-a")
        ], vendor: .codex)
        #expect(preview.isOrcaRecording)
        #expect(!preview.isDesktopRecording)

        let host = AgentProcess(id: "orca-app", pid: 42, name: "Orca", vendor: .orca,
            sourceKind: .desktopApp, sourceBadge: "데스크탑 앱", activityState: .unknown,
            cpuPercent: 0, memoryMB: 0, elapsedTime: "", commandLine: "",
            bundleIdentifier: "com.stablyai.orca", workingDirectory: nil, browserName: nil, tabURL: nil,
            elapsedSeconds: 1000)
        let recording = DetectedLocalSession(id: "/tmp/orca.jsonl", vendor: .codex, title: "Orca 테스트",
            projectName: "tmp", lastPrompt: nil, path: "/tmp", modifiedAt: date(100),
            sessionId: id, isOrcaRecording: preview.isOrcaRecording, activity: preview.activity)
        let processes = SessionActivityResolver.hudProcesses([host], sessions: [recording], now: date(110))
        #expect(processes.count == 2)
        #expect(processes.last?.vendor == .orca)
        #expect(processes.last?.activityState == .working)
        #expect(processes.last?.activitySessionKey == recording.conversationKey)
        var oldCompletion = recording
        oldCompletion.activity = SessionActivity(state: .completed, updatedAt: date(110), startedAt: date(100))
        #expect(SessionActivityResolver.hudProcesses([host], sessions: [oldCompletion], now: date(500)).count == 1)
    }

    @Test func codexStaysWorkingAcrossSilentIntervalsAndEndsOnMatchingEvent() throws {
        var preview = try codex([(100, "task_started", "a"), (101, "token_count", "a")])
        #expect(preview.activity.state == .working)
        #expect(preview.activity.updatedAt == date(100))
        preview.consume([try event(200, "task_complete", "a")], vendor: .codex)
        #expect(preview.activity.state == .completed)
        #expect(preview.activity.updatedAt == date(200))
    }

    @Test func otherTurnsAndSubagentsCannotCompleteTheCurrentTurn() throws {
        let preview = try codex([(100, "task_started", "a"), (110, "task_started", "b"), (120, "task_complete", "a")])
        #expect(preview.activity.state == .working)
        #expect(preview.activity.turnID == "b")
        var copy = preview
        copy.consume([try event(130, "task_complete", "child", root: "b")], vendor: .codex)
        #expect(copy.activity.state == .working)
    }

    @Test func codexCancellationAndFailureAreTerminalWithoutAnAnswer() throws {
        #expect(try codex([(100, "task_started", "a"), (110, "turn_aborted", "a")]).activity.state == .interrupted)
        #expect(try codex([(100, "task_started", "a"), (110, "turn_failed", "a")]).activity.state == .failed)
    }

    @Test func partialLinesAndMetadataDoNotInventActivity() throws {
        var preview = ChatLogPreview()
        preview.consume([Data(#"{"type":"event_msg","payload":{"type":"task_started"}"#.utf8)], vendor: .codex)
        #expect(preview.activity.state == .unknown)
        preview.consume([try JSONSerialization.data(withJSONObject: ["type": "session_meta", "payload": ["id": "a", "cwd": "/tmp"]])], vendor: .codex)
        #expect(preview.activity.state == .unknown)
    }

    @Test func claudeToolUseAndResultsContinueUntilTheActualEndOfTurn() throws {
        var preview = ChatLogPreview()
        preview.consume([
            try claude(100, "user", content: "질문"),
            try claude(101, "assistant", content: [["type": "tool_use", "id": "tool"]], stop: "tool_use"),
            try claude(102, "user", content: [["type": "tool_result", "tool_use_id": "tool", "content": "결과"]])
        ], vendor: .claude)
        #expect(preview.activity.state == .working)
        #expect(preview.activity.startedAt == date(100))
        preview.consume([try claude(103, "assistant", content: [["type": "text", "text": "완료"]], stop: "end_turn")], vendor: .claude)
        #expect(preview.activity.state == .completed)
        preview.consume([try claude(104, "user", content: "질문")], vendor: .claude)
        #expect(preview.activity.state == .working)
        #expect(preview.activity.startedAt == date(104))
    }

    @Test func claudeSidechainAndMetadataCannotFinishTheMainRequest() throws {
        var preview = ChatLogPreview()
        preview.consume([try claude(100, "user", content: "질문"),
                         try claude(101, "assistant", content: "다른 작업 완료", stop: "end_turn", sidechain: true)], vendor: .claude)
        #expect(preview.activity.state == .working)
        preview.consume([try claude(102, "user", content: "[Request interrupted by user]")], vendor: .claude)
        #expect(preview.activity.state == .interrupted)
    }

    @Test func permissionAndErrorSignalsDoNotLookLikeSuccessfulReplies() throws {
        var preview = ChatLogPreview()
        preview.consume([try claude(100, "user", content: "질문"), try JSONSerialization.data(withJSONObject: [
            "type": "system", "subtype": "permission_request", "timestamp": stamp(101)
        ])], vendor: .claude)
        #expect(preview.activity.state == .waiting)
        preview.consume([try JSONSerialization.data(withJSONObject: [
            "type": "assistant", "isApiErrorMessage": true, "timestamp": stamp(102)
        ])], vendor: .claude)
        #expect(preview.activity.state == .failed)
    }

    @Test func exactOpenTranscriptCanIdentifyCLIWhileDirectoryFallbackCannot() {
        let session = DetectedLocalSession(id: "/tmp/chat.jsonl", vendor: .codex, title: "채팅", projectName: "tmp",
            lastPrompt: "질문", path: "/tmp", modifiedAt: date(100), turn: ChatTurnPreview(question: "질문"))
        #expect(ChatActivityLink.cli(vendor: .codex, commandLine: "codex", directory: "/tmp", startedAt: nil, sessions: [session])?.isExact == false)
        #expect(ChatActivityLink.cli(vendor: .codex, commandLine: "codex", directory: "/tmp", startedAt: nil,
                                   sessions: [session], openFiles: [session.id])?.isExact == true)
    }

    @Test func desktopControlsRequireAnExplicitAgentSignal() {
        #expect(DesktopWorkActivity.state(buttonLabels: ["Stop", "Send", "Copy"], vendor: .cursor) == nil)
        #expect(DesktopWorkActivity.state(buttonLabels: ["Stop generating"], vendor: .chatgpt) == .working)
        #expect(DesktopWorkActivity.state(buttonLabels: ["Allow once", "Stop generating"], vendor: .codex) == .waiting)
        #expect(DesktopWorkActivity.state(buttonLabels: [], vendor: .claude) == nil)
        #expect(GeminiDesktopChat.Snapshot(messages: [], isGenerating: true).activityState == .working)
        #expect(GeminiDesktopChat.Snapshot(messages: [], isGenerating: false).activityState == .unknown)
    }

    @Test func largeLogsRetainStartsAndReplayAppendsWithoutReusingTruncatedState() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("large.jsonl")
        let head = try JSONSerialization.data(withJSONObject: ["type": "padding", "data": String(repeating: "h", count: 300_000)])
        let tail = try JSONSerialization.data(withJSONObject: ["type": "padding", "data": String(repeating: "t", count: 1_100_000)])
        var bytes = head + Data([10])
        bytes.append(try event(100, "task_started", "a"))
        bytes.append(Data([10]))
        bytes.append(tail)
        bytes.append(Data([10]))
        try bytes.write(to: file)
        #expect(ChatLogPreview.read(file, vendor: .codex).activity.state == .working)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        let completion = try event(200, "task_complete", "a")
        try handle.write(contentsOf: completion.prefix(completion.count / 2))
        #expect(ChatLogPreview.read(file, vendor: .codex).activity.state == .working)
        try handle.write(contentsOf: completion.suffix(completion.count - completion.count / 2) + Data([10]))
        try handle.close()
        #expect(ChatLogPreview.read(file, vendor: .codex).activity.state == .completed)
        try (try event(300, "task_started", "b") + Data([10])).write(to: file)
        #expect(ChatLogPreview.read(file, vendor: .codex).activity.turnID == "b")
        #expect(ChatLogPreview.read(file, vendor: .codex).activity.state == .working)
    }

    private func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }
    private func stamp(_ seconds: TimeInterval) -> String { date(seconds).formatted(.iso8601) }
    private func codex(_ events: [(TimeInterval, String, String)]) throws -> ChatLogPreview {
        var preview = ChatLogPreview()
        preview.consume(try events.map { try event($0.0, $0.1, $0.2) }, vendor: .codex)
        return preview
    }
    private func event(_ seconds: TimeInterval, _ type: String, _ turn: String, root: String? = nil) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["type": "event_msg", "timestamp": stamp(seconds),
            "payload": ["type": type, "turn_id": turn, "root_turn_id": root ?? turn]])
    }
    private func claude(_ seconds: TimeInterval, _ type: String, content: Any, stop: String? = nil, sidechain: Bool = false) throws -> Data {
        var message: [String: Any] = ["content": content]
        if let stop { message["stop_reason"] = stop }
        return try JSONSerialization.data(withJSONObject: ["type": type, "timestamp": stamp(seconds),
            "uuid": String(seconds), "isSidechain": sidechain, "message": message])
    }
}
