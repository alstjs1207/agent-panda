import Foundation
import Testing
@testable import AgentDock

private func expectFailure(_ reason: String, sourceLocation: SourceLocation = #_sourceLocation, _ run: () throws -> Void) {
    do {
        try run()
        Issue.record("Expected failure: \(reason)", sourceLocation: sourceLocation)
    } catch {
        #expect(error.localizedDescription.contains(reason), sourceLocation: sourceLocation)
    }
}

private func withDirectory(_ run: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try run(directory)
}

struct DataStoreTests {
    @MainActor
    @Test func shortcutDragSwapsOccupiedSlotsAndPersistsWidgetOrder() throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("store_v3.json")
            let store = DataStore(storeURL: url, startTimer: false)
            let first = try #require(store.shortcutApp(at: 1))
            let second = try #require(store.shortcutApp(at: 2))
            store.togglePin(first)

            store.moveShortcut(first.id, from: 1, to: 2)
            #expect(store.shortcutApp(at: 1)?.id == second.id)
            #expect(store.shortcutApp(at: 2)?.id == first.id)
            #expect(store.shortcutApp(at: 2)?.isPinned == false)

            let reopened = DataStore(storeURL: url, startTimer: false)
            #expect(DataStore.shortcutSlots.map { reopened.shortcutApp(at: $0)?.id }
                    == DataStore.shortcutSlots.map { store.shortcutApp(at: $0)?.id })
        }
    }

    @MainActor
    @Test func shortcutDragMovesToEmptySlotAndIgnoresAnOutdatedSource() throws {
        try withDirectory { directory in
            let store = DataStore(storeURL: directory.appendingPathComponent("store_v3.json"), startTimer: false)
            let first = try #require(store.shortcutApp(at: 1))
            #expect(store.shortcutApp(at: 9) == nil)

            store.moveShortcut(first.id, from: 1, to: 9)
            let arranged = store.apps
            #expect(store.shortcutApp(at: 1) == nil)
            #expect(store.shortcutApp(at: 9)?.id == first.id)
            store.moveShortcut(first.id, from: 1, to: 2)
            store.moveShortcut(first.id, from: 9, to: 10)
            #expect(store.apps == arranged)
        }
    }

    @MainActor
    @Test func testCorruptFileSurvivesLoadAndSubsequentChanges() async throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("store_v3.json")
            let original = Data(#"{"apps":[],"sessions":["#.utf8)
            try original.write(to: url)

            let store = DataStore(storeURL: url, startTimer: false)
            #expect(store.isSaveBlocked)
            #expect(store.persistenceError != nil)
            store.addPrompt(PromptSnippet(title: "temporary", tag: "", body: "edit"))
            #expect(try Data(contentsOf: url) == original)
        }
    }

    @MainActor
    @Test func testUnreadablePathDoesNotBecomeAStoreFile() async throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("store_v3.json")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            let marker = url.appendingPathComponent("keep")
            try Data("original".utf8).write(to: marker)

            let store = DataStore(storeURL: url, startTimer: false)
            store.save()
            #expect(store.isSaveBlocked)
            #expect(try String(contentsOf: marker, encoding: .utf8) == "original")
        }
    }

    @MainActor
    @Test func testExternalReplacementIsPreservedAndCanBeReloaded() async throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("store_v3.json")
            let store = DataStore(storeURL: url, startTimer: false)
            let prompt = PromptSnippet(title: "already saved", tag: "", body: "")
            let state = PersistedState(apps: [], sessions: [], prompts: [prompt], workspaces: [])
            let replacement = try JSONEncoder().encode(state)
            try replacement.write(to: url, options: .atomic)

            store.addPrompt(PromptSnippet(title: "temporary", tag: "", body: "edit"))
            #expect(store.isSaveBlocked)
            #expect(try Data(contentsOf: url) == replacement)
            store.load()
            #expect(store.prompts == [prompt])
            #expect(!store.isSaveBlocked)
            store.deletePrompt(prompt)
            #expect(try JSONDecoder().decode(PersistedState.self, from: Data(contentsOf: url)).prompts == [])
        }
    }

    @MainActor
    @Test func testLegacyStoreMigratesWithoutChangingOriginal() async throws {
        try withDirectory { directory in
            let legacy = directory.appendingPathComponent("store.json")
            let current = directory.appendingPathComponent("store_v3.json")
            let sessionID = UUID()
            let legacyData = Data("""
            {"apps":[],"workspaces":[],"sessions":[{"id":"\(sessionID.uuidString)","title":"Old session","vendor":"Gemini","status":"진행 중","workspacePath":"/tmp","linkURL":"","notes":"keep","createdAt":1,"updatedAt":2}]}
            """.utf8)
            try legacyData.write(to: legacy)
            let migrated = DataStore(storeURL: current, legacyURL: legacy, startTimer: false)
            #expect(migrated.sessions.first?.id == sessionID)
            #expect(migrated.sessions.first?.notes == "keep")
            #expect(migrated.sessions.first?.elapsedSeconds == 0)
            #expect(try Data(contentsOf: legacy) == legacyData)
            #expect(DataStore(storeURL: current, startTimer: false).sessions == migrated.sessions)
        }
    }
}

struct WidgetChatTests {
    @Test func usesOneLiveWindowPerServiceAndKeepsServiceOrder() {
        let gemini = process("gemini", vendor: .gemini, topic: "활성 Gemini 대화")
        let background = process("codex-old", vendor: .codex, topic: "다른 대화", activeAt: 3)
        let working = process("codex-working", vendor: .codex, topic: "진행 중인 Codex 대화", activeAt: 2, activity: .working)
        let claude = process("claude", vendor: .claude, topic: "활성 Claude 대화")
        let openTab = browser("gemini-web", vendor: .gemini, topic: "다른 Gemini 탭", selected: true)

        let chats = WidgetChat.current(in: [claude, openTab, background, working, gemini])

        #expect(chats.map(\.id) == [.gemini, .codex, .claude])
        #expect(chats.map(\.process.id) == [gemini.id, working.id, claude.id])
    }

    @Test func skipsSettingsCLIAndOldRecordAndUsesTheSelectedChatTab() {
        let settings = process("settings", vendor: .gemini, topic: "사용량 한도")
        var oldRecord = process("generic", vendor: .claude, topic: nil)
        oldRecord.recentChatTitle = "이전에 열었던 대화"
        let cli = process("terminal", vendor: .codex, topic: "CLI 세션", source: .cli)
        let unselected = browser("other-tab", vendor: .gemini, topic: "백그라운드 탭", selected: false)
        let selected = browser("active-tab", vendor: .gemini, topic: "선택한 대화 탭", selected: true)

        let chats = WidgetChat.current(in: [settings, oldRecord, cli, unselected, selected])

        #expect(chats.map(\.process.id) == [selected.id])
        #expect(chats.map(\.title) == ["선택한 대화 탭"])
        #expect(WidgetChat.current(in: [settings, oldRecord, cli]).isEmpty)
    }

    private func process(_ id: String, vendor: AgentVendor, topic: String?, activeAt: TimeInterval = 1,
                         activity: AgentActivityState = .idle, source: ProcessSourceKind = .desktopApp) -> AgentProcess {
        AgentProcess(id: id, pid: 1234, name: vendor.rawValue, vendor: vendor, sourceKind: source,
                     sourceBadge: "", activityState: activity, cpuPercent: 0, memoryMB: 0, elapsedTime: "",
                     commandLine: "", bundleIdentifier: nil, workingDirectory: nil, browserName: nil, tabURL: nil,
                     chatTopic: topic, desktopWindowTitle: topic ?? vendor.rawValue,
                     lastActiveAt: Date(timeIntervalSince1970: activeAt))
    }

    private func browser(_ id: String, vendor: AgentVendor, topic: String, selected: Bool) -> AgentProcess {
        var tab = process(id, vendor: vendor, topic: topic, source: .browserTab)
        tab.browserTarget = BrowserTabTarget(browserID: "com.google.Chrome", browserName: "Chrome", windowID: "1",
                                             tabID: id, position: 1, url: "https://gemini.google.com/app/0123456789abcdef",
                                             isSelected: selected)
        return tab
    }
}

struct WidgetReplyTests {
    @Test func codexAndClaudeIgnoreProgressAndRecordFinalReplies() throws {
        var codex = ChatLogPreview()
        codex.consume([
            Data(#"{"timestamp":"2026-12-22T05:00:01Z","type":"event_msg","payload":{"type":"agent_message","phase":"commentary","message":"working"}}"#.utf8),
            Data(#"{"timestamp":"2026-12-22T05:00:02Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"helper","root_turn_id":"root","last_agent_message":"helper result"}}"#.utf8)
        ], vendor: .codex)
        #expect(codex.latestReplyCompletedAt == nil)
        codex.consume([Data(#"{"timestamp":"2026-12-22T05:00:03.002Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"root","root_turn_id":"root","last_agent_message":"Done"}}"#.utf8)], vendor: .codex)
        #expect(codex.latestReplyCompletedAt != nil)

        var claude = ChatLogPreview()
        claude.consume([
            Data(#"{"timestamp":"2026-12-22T05:00:01Z","type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"text","text":"working"}]}}"#.utf8),
            Data(#"{"timestamp":"2026-12-22T05:00:02Z","type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":"internal"}]}}"#.utf8)
        ], vendor: .claude)
        #expect(claude.latestReplyCompletedAt == nil)
        claude.consume([Data(#"{"timestamp":"2026-12-22T05:00:03Z","type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Done"}]}}"#.utf8)], vendor: .claude)
        #expect(claude.latestReplyCompletedAt != nil)
    }

    @Test func oldAndCLICompletionsNeverRelightDesktopShortcuts() {
        let start = Date(timeIntervalSince1970: 100)
        var observer = WidgetReplyObserver(startedAt: start)
        func session(_ vendor: AgentVendor, at offset: TimeInterval, desktop: Bool) -> DetectedLocalSession {
            let date = start.addingTimeInterval(offset)
            return DetectedLocalSession(id: "fixture", vendor: vendor, title: "Fixture", projectName: "QA", lastPrompt: nil,
                                        path: "/tmp", modifiedAt: date, isDesktopRecording: desktop, latestReplyCompletedAt: date)
        }
        let samples = [session(.claude, at: -1, desktop: true), session(.claude, at: 3, desktop: false),
                       session(.codex, at: 1, desktop: true)]
        let first = observer.completedDesktopReplies(in: samples)
        let repeated = observer.completedDesktopReplies(in: samples)
        let next = observer.completedDesktopReplies(in: [session(.codex, at: 2, desktop: true)])
        #expect(first == [.codex])
        #expect(repeated.isEmpty)
        #expect(next == [.codex])
    }

    @Test func geminiNotifiesOnNewFinishedReplyWithoutNotifyingOnHistoryOrStreaming() {
        let first = GeminiMessage(id: "desktop-0", isUser: true, text: "첫 질문")
        let next = GeminiMessage(id: "desktop-2", isUser: true, text: "두 번째 질문")
        let other = GeminiMessage(id: "desktop-0", isUser: true, text: "다른 대화")
        let answer = GeminiMessage(id: "desktop-1", isUser: false, text: "답변", hasFinalReplyControls: true)
        let nextAnswer = GeminiMessage(id: "desktop-3", isUser: false, text: "답변 둘", hasFinalReplyControls: true)
        var observer = WidgetReplyObserver()
        let initial = observer.geminiReplyCompleted(.init(messages: [first, answer], isGenerating: false), pid: 1, title: "Chat")
        let streaming = observer.geminiReplyCompleted(.init(messages: [first, answer, next, nextAnswer], isGenerating: true), pid: 1, title: "Chat")
        let complete = observer.geminiReplyCompleted(.init(messages: [first, answer, next, nextAnswer], isGenerating: false), pid: 1, title: "Chat")
        let repeated = observer.geminiReplyCompleted(.init(messages: [first, answer, next, nextAnswer], isGenerating: false), pid: 1, title: "Chat")
        let switched = observer.geminiReplyCompleted(.init(messages: [other, answer], isGenerating: false), pid: 1, title: "Old chat")
        let finishedBetweenPolls = observer.geminiReplyCompleted(.init(messages: [other, answer, next, nextAnswer], isGenerating: false), pid: 1, title: "Old chat")
        #expect([initial, streaming, complete, repeated, switched, finishedBetweenPolls] == [false, false, true, false, false, true])
    }
}

struct AgentSessionLauncherTests {
    private func simulateTerminal(_ script: URL, bin: URL? = nil) throws {
        let path = bin.map { "\($0.path):/usr/bin:/bin" } ?? "/usr/bin:/bin"
        _ = try SystemCommand.run("/usr/bin/env", ["PATH=\(path)", "/bin/sh", script.path])
    }

    private func fakeCLI(_ name: String, body: String, in directory: URL) throws -> URL {
        let bin = directory.appendingPathComponent("tools", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let script = bin.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(body)".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        return bin
    }

    private func initializeRepository(_ repo: URL) throws {
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: false)
        let initResult = try SystemCommand.run("/usr/bin/git", ["-C", repo.path, "init", "-q"])
        #expect(initResult.status == 0, Comment(rawValue: initResult.stderr))
        let commit = try SystemCommand.run("/usr/bin/git", ["-C", repo.path, "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-qm", "Fixture"])
        #expect(commit.status == 0, Comment(rawValue: commit.stderr))
    }

    @Test func testInvalidFolderAndNonRepoNeverReachTerminal() throws {
        try withDirectory { directory in
            let missing = AgentSessionRequest(cli: .gemini, directory: directory.appendingPathComponent("missing").path, prompt: "", useWorktree: false, branch: "")
            expectFailure("작업 폴더를 찾을 수 없습니다") { try AgentSessionLauncher.launch(missing, submitToTerminal: { _ in Issue.record("Invalid directory reached Terminal") }) }
            let nonRepo = AgentSessionRequest(cli: .gemini, directory: directory.path, prompt: "", useWorktree: true, branch: "agent/task")
            expectFailure("Git 저장소") { try AgentSessionLauncher.launch(nonRepo, submitToTerminal: { _ in Issue.record("Non-repo reached Terminal") }) }
        }
    }

    @Test func testInvalidBranchFailsBeforeTerminal() throws {
        try withDirectory { directory in
            let repo = directory.appendingPathComponent("repo")
            try initializeRepository(repo)
            let request = AgentSessionRequest(cli: .gemini, directory: repo.path, prompt: "", useWorktree: true, branch: "invalid branch")
            expectFailure("브랜치 이름") { try AgentSessionLauncher.launch(request, submitToTerminal: { _ in Issue.record("Invalid branch reached Terminal") }) }
        }
    }

    @Test func testMissingCLIAndEarlyFailureReachCaller() throws {
        try withDirectory { directory in
            let request = AgentSessionRequest(cli: .gemini, directory: directory.path, prompt: "", useWorktree: false, branch: "")
            expectFailure("gemini 명령") { try AgentSessionLauncher.launch(request, submitToTerminal: { try simulateTerminal($0) }) }
            let bin = try fakeCLI("gemini", body: "exit 42\n", in: directory)
            expectFailure("종료 코드 42") { try AgentSessionLauncher.launch(request, submitToTerminal: { try simulateTerminal($0, bin: bin) }) }
        }
    }

    @Test func testWorktreeUsesRepoRootAndNeverReusesAnOccupiedDirectory() throws {
        try withDirectory { directory in
            let repo = directory.appendingPathComponent("repo")
            try initializeRepository(repo)
            let subdirectory = repo.appendingPathComponent("nested")
            try FileManager.default.createDirectory(at: subdirectory, withIntermediateDirectories: false)
            let bin = try fakeCLI("gemini", body: "printf '%s' \"$1\" > args.txt\n", in: directory)
            let prompt = "--첫 줄 '호출'\n두 번째 줄"
            let request = AgentSessionRequest(cli: .gemini, directory: subdirectory.path, prompt: prompt, useWorktree: true, branch: "agent/task")
            try AgentSessionLauncher.launch(request, submitToTerminal: { try simulateTerminal($0, bin: bin) })

            let destination = directory.appendingPathComponent("wt-agent-task")
            let args = destination.appendingPathComponent("args.txt")
            #expect(try String(contentsOf: args, encoding: .utf8) == "--prompt-interactive=\(prompt)")
            expectFailure("이미 존재") { try AgentSessionLauncher.launch(request, submitToTerminal: { try simulateTerminal($0, bin: bin) }) }
            #expect(try String(contentsOf: args, encoding: .utf8) == "--prompt-interactive=\(prompt)")
        }
    }

    @Test func testProcessRunnerHandlesLargeStdoutAndStderr() throws {
        let result = try SystemCommand.run("/bin/sh", ["-c", "head -c 150000 /dev/zero; head -c 170000 /dev/zero >&2; exit 11"])
        #expect(result.status == 11)
        #expect(result.stdout.utf8.count == 150_000)
        #expect(result.stderr.utf8.count == 170_000)
    }
}

struct GeminiChatTests {
    @Test func testJSONLReadsPartsWithoutShowingInjectedContextOrThoughts() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("session-test.jsonl")
            let lines = [
                #"{"sessionId":"real-id","kind":"main"}"#,
                #"{"id":"boot","type":"user","content":[{"text":"<session_context>machine info</session_context>"}]}"#,
                #"{"id":"a","type":"user","content":[{"text":"첫 질문"},{"text":"두 번째 줄"}]}"#,
                #"{"id":"b","type":"gemini","content":[{"thought":true,"text":"internal thought"},{"text":"답변"}]}"#,
                #"{"id":"c","type":"user","content":["missing""#
            ]
            try Data(lines.joined(separator: "\n").utf8).write(to: file)
            let chat = try GeminiSessionReader.read(file)
            #expect(chat.sessionID == "real-id")
            #expect(chat.lastPrompt == "첫 질문\n두 번째 줄")
            #expect(chat.messages.map(\.text) == ["첫 질문\n두 번째 줄", "답변"])
        }
    }

    @Test func testLargeLegacyFileRetainsExactIDAndLastPrompt() throws {
        try withDirectory { directory in
            let path = directory.appendingPathComponent("session-large.json")
            let data = try JSONSerialization.data(withJSONObject: [
                "sessionId": "full-session-id",
                "messages": [
                    ["id": "1", "type": "gemini", "content": String(repeating: "a", count: 600_000)],
                    ["id": "2", "type": "user", "content": ["parts": [["text": "최근 질문"]]]]
                ]
            ], options: .prettyPrinted)
            try data.write(to: path)
            let chat = try GeminiSessionReader.read(path)
            #expect(chat.sessionID == "full-session-id")
            #expect(chat.previewTitle == "최근 질문")
            #expect(chat.messages.count == 2)
        }
    }

    @Test func testJSONLReplaysReplacementAndRewind() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("session-edited.jsonl")
            let lines = [
                #"{"sessionId":"id","kind":"main"}"#,
                #"{"id":"q","type":"user","content":"wrong"}"#,
                #"{"$patch":{"id":"q","content":"corrected"}}"#,
                #"{"id":"old","type":"gemini","content":"old response"}"#,
                #"{"$rewindTo":"old"}"#,
                #"{"id":"final","type":"gemini","content":"new response"}"#,
                #"{"$set":{"summary":"Edited session"}}"#
            ]
            try Data(lines.joined(separator: "\n").utf8).write(to: file)
            let chat = try GeminiSessionReader.read(file)
            #expect(chat.lastPrompt == "corrected")
            #expect(chat.previewTitle == "Edited session")
            #expect(chat.messages.map(\.text) == ["corrected", "new response"])
        }
    }

    @Test func testDesktopTranscriptIgnoresSidebarAndComposer() {
        typealias AX = GeminiDesktopChat.Node
        let window = AX(role: "AXWindow", children: [
            AX(role: "AXScrollArea", children: [
                AX(role: "AXList", children: [AX(role: "AXRow", children: [AX(role: "AXStaticText", text: "Private sidebar title")])])
            ]),
            AX(role: "AXTextArea", text: "Unsent prompt"),
            AX(role: "AXScrollArea", children: [
                AX(role: "AXGroup", children: [
                    AX(role: "AXRow", children: [AX(role: "AXCell", children: [AX(role: "AXHeading", text: "질문")])]),
                    AX(role: "AXRow", children: [AX(role: "AXCell", children: [AX(role: "AXStaticText", text: "답변"), AX(role: "AXButton", text: "대답 복사")])])
                ])
            ])
        ])
        let result = GeminiDesktopChat.transcript(in: window)
        #expect(result.map(\.text) == ["질문", "답변"])
        #expect(result.map(\.isUser) == [true, false])
    }

    @Test func desktopReplyControlsKeepMarkdownHeadingAndTextInTheAnswer() {
        typealias AX = GeminiDesktopChat.Node
        let window = AX(role: "AXWindow", children: [AX(role: "AXScrollArea", children: [
            AX(role: "AXRow", children: [AX(role: "AXHeading", text: "로그인 오류 해결 방법?")]),
            AX(role: "AXRow", children: [
                AX(role: "AXGroup", children: [
                    AX(role: "AXHeading", text: "해결 방법"),
                    AX(role: "AXTextArea", text: "계정 설정을 확인하세요.")
                ]),
                AX(role: "AXButton", text: "대답 복사", identifier: "copy-button")
            ]),
            AX(role: "AXRow", children: [AX(role: "AXGroup", text: "Gemini는 AI이며 실수를 할 수 있습니다.")])
        ])])
        let messages = GeminiDesktopChat.transcript(in: window)
        #expect(messages.map(\.isUser) == [true, false])
        #expect(ChatTurnPreview.lastTurn(in: messages) == ChatTurnPreview(question: "로그인 오류 해결 방법?", answer: "해결 방법 계정 설정을 확인하세요."))
    }

    @Test func desktopImageCardKeepsCaptionAndDoesNotLeakIntoTheNextTurn() {
        typealias AX = GeminiDesktopChat.Node
        let question = AX(role: "AXRow", children: [AX(role: "AXHeading", text: "이미지 만들어줘")])
        let caption = AX(role: "AXRow", children: [
            AX(role: "AXStaticText", text: "요청한 장면입니다."),
            AX(role: "AXButton", identifier: "copy-button")
        ])
        let card = AX(role: "AXRow", children: [
            AX(role: "AXButton", text: "접힌 생성 진행 상태"),
            AX(role: "AXButton", text: "근접 구도로 완성했습니다.\u{fffc}", identifier: "tab_stop_rich_image_card_0"),
            AX(role: "AXButton", text: "대답 복사", identifier: "copy-button")
        ])
        let next = AX(role: "AXRow", children: [AX(role: "AXHeading", text: "새 질문")])
        func preview(_ rows: [AX]) -> ChatTurnPreview {
            let window = AX(role: "AXWindow", children: [AX(role: "AXScrollArea", children: rows)])
            return .lastTurn(in: GeminiDesktopChat.transcript(in: window))
        }
        #expect(preview([question, caption, card]) == ChatTurnPreview(
            question: "이미지 만들어줘", answer: "요청한 장면입니다. 근접 구도로 완성했습니다.", answerHasImage: true
        ))
        #expect(preview([question, card, next]) == ChatTurnPreview(question: "새 질문"))
        let imageOnly = AX(role: "AXRow", children: [AX(role: "AXButton", identifier: "tab_stop_rich_image_card_1")])
        #expect(preview([question, imageOnly]) == ChatTurnPreview(question: "이미지 만들어줘", answerHasImage: true))
    }
}

struct DetectionTests {
    @Test func geminiUsageSeparatesShortAndWeeklyLimitsFromCredits() {
        let quota = GeminiAppUsage.parse([
            "방금 업데이트됨 현재 사용량", "1% 사용됨", "오전 12:46에 초기화 주간 한도 5% 사용됨",
            "12월 26일 오후 2:46에 초기화 AI 크레딧 사용 0 크레딧 남음"
        ])
        #expect(quota?.usedPercent == 1)
        #expect(quota?.weeklyUsedPercent == 5)
        #expect(quota?.statusLabel == "오전 12:46에 초기화")
        #expect(quota?.weeklyResetText == "12월 26일 오후 2:46에 초기화")
    }

    @Test func geminiUsageRequiresBothLabeledWindowsAndAcceptsZero() {
        #expect(GeminiAppUsage.parse(["Current usage 10% used Weekly limit AI credits 89% used"]) == nil)
        #expect(GeminiAppUsage.parse(["Current usage 101% used Weekly limit 4% used"]) == nil)
        #expect(GeminiAppUsage.parse(["Current usage 2% used Weekly limit 8% remaining"]) == nil)
        let quota = GeminiAppUsage.parse(["Current usage 0% used Resets at 5:46 PM", "Weekly limit 1% used Resets Oct 21 at 12:43 PM"])
        #expect(quota?.percentLabel == "0%")
        #expect(quota?.statusLabel == "Resets at 5:46 PM")
        #expect(quota?.weeklyResetText == "Resets Oct 21 at 12:43 PM")
    }

    @MainActor @Test func missingRegisteredMacAppReportsFailure() {
        let app = ManagedApp(name: "Missing \(UUID().uuidString)", subtitle: "", category: .other, launchKind: .macApp,
                             target: "/missing/\(UUID().uuidString).app", processKeywords: [], symbolName: "app", accentHex: "000000")
        var failure: String?
        AppLauncher.launch(app) { failure = $0 }
        #expect(failure?.contains("앱을 찾지 못했습니다") == true)
    }

    @Test func testWebShortcutNormalizesBareAddressWithoutMistakingCommandsForLinks() {
        #expect(AppLaunchKind.webURL(for: "gemini.google.com/app")?.absoluteString == "https://gemini.google.com/app")
        #expect(AppLaunchKind.webURL(for: "http://localhost:3000")?.absoluteString == "http://localhost:3000")
        #expect(AppLaunchKind.webURL(for: "./script.sh") == nil)
        #expect(AppLaunchKind.webURL(for: "python3.12") == nil)
        #expect(AppLaunchKind.webURL(for: "codex -C ./repo") == nil)
    }

    @Test func testBrowserClassificationUsesHostAndExactCodexPath() {
        #expect(ProcessMonitor.browserVendor(for: "https://gemini.google.com/u/1/app/abcdef0123456789") == .gemini)
        #expect(ProcessMonitor.browserVendor(for: "https://chatgpt.com/codex/tasks/task_12345678") == .codex)
        #expect(ProcessMonitor.browserVendor(for: "https://chatgpt.com/c/11111111-1111-4111-8111-111111111111") == .chatgpt)
        #expect(ProcessMonitor.browserVendor(for: "https://gemini.google.com/app") == nil)
        #expect(ProcessMonitor.browserVendor(for: "https://chatgpt.com/codex/tasks") == nil)
        #expect(ProcessMonitor.browserVendor(for: "https://chatgpt.com/codex-news") == nil)
        #expect(ProcessMonitor.browserVendor(for: "https://www.perplexity.ai/ko/hub/legal/privacy-notice") == nil)
        #expect(ProcessMonitor.browserVendor(for: "https://claude.ai/new") == nil)
        #expect(ProcessMonitor.browserVendor(for: "https://example.invalid/?next=https://gemini.google.com") == nil)
        #expect(ProcessMonitor.browserVendor(for: "https://gemini.google.com.example.invalid/chat") == nil)
    }

    @Test func testUnknownQuotaDoesNotDisplayZeroAndShortWindowDoesNotCountAsWeekly() {
        let quota = AgentQuotaUsage(
            vendor: .codex, windowLabel: "주간 한도", shortWindow: "주간",
            usedPercent: 0, resetDate: nil, isFiveHourWindow: false, isOfficialQuota: false
        )
        #expect(quota.percentLabel == "—")
        #expect(quota.statusLabel == "확인 불가")
        let short: [String: Any] = ["limit_window_seconds": 18_000.0, "used_percent": 75.0]
        let weekly: [String: Any] = ["limit_window_seconds": 604_800.0, "used_percent": 10.0]
        #expect(AgentOrchestrator.weeklyCodexBucket([short], unit: "limit_window_seconds", duration: 604_800) == nil)
        #expect(AgentOrchestrator.weeklyCodexBucket([short, weekly], unit: "limit_window_seconds", duration: 604_800)?["used_percent"] as? Double == 10)
    }
}

struct ActiveChatPreviewTests {
    @Test func restoresCodexQuestionFinalAnswerAndThreadTitle() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("rollout.jsonl")
            let index = directory.appendingPathComponent("session_index.jsonl")
            let id = "11111111-1111-4111-8111-111111111111"
            let lines = [
                #"{"type":"session_meta","payload":{"id":"\#(id)","cwd":"/tmp/repo","originator":"Codex Desktop"}}"#,
                #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"현재 대화 확인"}]}}"#,
                #"{"type":"response_item","payload":{"type":"message","role":"assistant","phase":"commentary","content":[{"type":"output_text","text":"중간 보고"}]}}"#,
                #"{"type":"event_msg","payload":{"type":"agent_message","phase":"final_answer","message":"실제 답변"}}"#,
                #"{"type":"response_item","payload":{"type":"message","role":"assistant","phase":"final_answer","content":[{"type":"output_text","text":"실제 답변"}]}}"#
            ]
            try Data(lines.joined(separator: "\n").utf8).write(to: file)
            try Data(#"{"id":"\#(id)","thread_name":"실행 중인 작업"}"#.utf8).write(to: index)

            let entry = ChatLogPreview.read(file, vendor: .codex)
            #expect(entry.sessionID == id)
            #expect(entry.directory == "/tmp/repo")
            #expect(entry.isDesktopRecording)
            #expect(entry.turn == ChatTurnPreview(question: "현재 대화 확인", answer: "실제 답변"))
            #expect(ChatLogPreview.codexTitles(at: index)[id] == "실행 중인 작업")
        }
    }

    @Test func restoresClaudeTitleAndKeepsToolOutputOutOfTheTurn() throws {
        try withDirectory { directory in
            let file = directory.appendingPathComponent("claude.jsonl")
            let lines = [
                #"{"type":"custom-title","customTitle":"Claude 작업"}"#,
                #"{"type":"user","cwd":"/tmp/repo","entrypoint":"claude-desktop","message":{"role":"user","content":"실제 질문"}}"#,
                #"{"type":"user","isMeta":true,"message":{"role":"user","content":"메타데이터"}}"#,
                #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"도구 출력"}]}}"#,
                #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"thinking","text":"내부 기록"},{"type":"text","text":"실제 답변"}]}}"#,
                #"{"type":"assistant","isSidechain":true,"message":{"role":"assistant","content":[{"type":"text","text":"다른 에이전트"}]}}"#
            ]
            try Data(lines.joined(separator: "\n").utf8).write(to: file)
            let entry = ChatLogPreview.read(file, vendor: .claude)

            #expect(entry.title == "Claude 작업")
            #expect(entry.isDesktopRecording)
            #expect(entry.turn == ChatTurnPreview(question: "실제 질문", answer: "실제 답변"))
        }
    }

    @Test func explicitResumeIsExactAndProjectFallbackDoesNotConfuseNamesakeDirectories() {
        let id = "11111111-1111-4111-8111-111111111111"
        let start = Date()
        let intended = fixture(id, path: "/tmp/first/project", modified: start.addingTimeInterval(25))
        let other = fixture("22222222-2222-4222-8222-222222222222", path: "/tmp/second/project", modified: start.addingTimeInterval(45))
        let sessions = [other, intended]
        let explicit = ChatActivityLink.cli(vendor: .codex, commandLine: "codex resume \(id)", directory: nil, startedAt: start, sessions: sessions)
        #expect(explicit?.isExact == true)
        #expect(explicit?.session.id == id)
        let inferred = ChatActivityLink.cli(vendor: .codex, commandLine: "codex", directory: intended.path, startedAt: start, sessions: sessions)
        #expect(inferred?.session.id == id)
        #expect(inferred?.isExact == false)
        let desktop = ChatActivityLink.desktop(vendor: .codex, windowTitle: "Unrelated title", sessions: sessions)
        #expect(desktop?.isExact == false)
        #expect(desktop?.session.id == other.id)
    }

    @Test func latestGeminiQuestionDoesNotShowPreviousAnswer() {
        let messages = [
            GeminiMessage(id: "one", isUser: true, text: "첫 질문"),
            GeminiMessage(id: "two", isUser: false, text: "첫 답변"),
            GeminiMessage(id: "three", isUser: true, text: "최근 질문")
        ]
        #expect(ChatTurnPreview.lastTurn(in: messages) == ChatTurnPreview(question: "최근 질문"))
        let answer = GeminiMessage(id: "four", isUser: false, text: "최근 답변")
        #expect(ChatTurnPreview.lastTurn(in: messages + [answer]).answer == "최근 답변")
    }

    @Test func desktopPrefersDesktopHistoryAndIgnoresGuardianReview() {
        var log = ChatLogPreview()
        log.consume([Data(#"{"type":"session_meta","payload":{"originator":"Codex Desktop","thread_source":"guardian_review"}}"#.utf8)], vendor: .codex)
        #expect(log.isSubagent)
        let now = Date()
        var desktop = fixture("desktop", path: "/tmp/repo", modified: now)
        desktop.isDesktopRecording = true
        let newerCLI = fixture("cli", path: "/tmp/repo", modified: now.addingTimeInterval(10))
        let sessions = [newerCLI, desktop]
        #expect(ChatActivityLink.desktop(vendor: .codex, windowTitle: nil, sessions: sessions)?.session.id == "desktop")
        #expect(ChatActivityLink.cli(vendor: .codex, commandLine: "codex", directory: "/tmp/repo", startedAt: now, sessions: sessions)?.session.id == "cli")
    }

    private func fixture(_ id: String, path: String, modified: Date) -> DetectedLocalSession {
        DetectedLocalSession(
            id: id, vendor: .codex, title: id, projectName: "project", lastPrompt: "질문", path: path,
            modifiedAt: modified, sessionId: id, turn: ChatTurnPreview(question: "질문")
        )
    }
}

struct ExactNavigationTests {
    private let url = "https://gemini.google.com/app/abcdef0123456789"

    @Test func chromeIsScannedByBundleIDAndNonChatsDoNotEnterTheList() {
        let fs = "\u{1f}"
        let rs = "\u{1e}"
        let feed = "SCAN:1:3:0" + rs + [
            ["window-44", "tab-72", "1", "true", url, "Chat\nWith ||| Separators"],
            ["44", "73", "2", "false", "https://gemini.google.com/app", "Gemini"],
            ["44", "74", "3", "false", "https://www.perplexity.ai/ko/hub/legal/privacy-notice", "Privacy"]
        ].map { $0.joined(separator: fs) }.joined(separator: rs)
        let result = BrowserTabs.scan(runningBundleIDs: ["com.google.chrome"]) { script in
            #expect(script.contains("tell application id \"com.google.Chrome\""))
            return SystemCommand.Result(status: 0, stdout: feed, stderr: "")
        }
        #expect(result.unavailable.isEmpty)
        #expect(result.tabs.map(\.id) == ["browser:com.google.Chrome:tab:tab-72"])
        #expect(result.tabs.first?.chatTopic == "Chat With ||| Separators")
        #expect(result.tabs.first?.browserTarget?.isSelected == true)
    }

    @Test func chromeFocusRejectsClosedOrReplacedTabWithoutFocusingAnotherURL() throws {
        let target = BrowserTabTarget(browserID: "com.google.Chrome", browserName: "Chrome", windowID: "window-44", tabID: "tab-72", position: 1, url: url)
        try BrowserTabs.focus(target) { script in
            #expect(script.contains("(id of t as text) is \"tab-72\""))
            #expect(script.contains("(URL of t) is \"\(url)\""))
            #expect(!script.contains("starts with"))
            return SystemCommand.Result(status: 0, stdout: "FOUND\n", stderr: "")
        }
        expectFailure("닫혔거나") {
            try BrowserTabs.focus(target) { _ in SystemCommand.Result(status: 0, stdout: "NOT_FOUND\n", stderr: "") }
        }
    }

    @Test func laterChromePollRemovesClosedConversationAndReportsPermissionFailure() {
        let feed = ["41", "3", "1", "false", url, "Conversation"].joined(separator: "\u{1f}") + "\u{1e}"
        let open = BrowserTabs.scan(runningBundleIDs: ["com.google.chrome"]) { _ in
            SystemCommand.Result(status: 0, stdout: feed, stderr: "")
        }
        let closed = BrowserTabs.scan(runningBundleIDs: ["com.google.chrome"]) { _ in
            SystemCommand.Result(status: 0, stdout: "", stderr: "")
        }
        let denied = BrowserTabs.scan(runningBundleIDs: ["com.google.chrome"]) { _ in
            SystemCommand.Result(status: 1, stdout: "", stderr: "Not authorized (-1743)")
        }
        #expect(open.tabs.count == 1)
        #expect(closed.tabs.isEmpty)
        #expect(denied.unavailable == ["Chrome 자동화 권한 필요"])
    }

    @Test func dedupUsesConversationIDAndNeverHidesADistinctSameTitle() {
        let now = Date()
        let id = "11111111-1111-4111-8111-111111111111"
        let original = recording("first-file", id: id, when: now)
        let duplicate = recording("other-file", id: id.uppercased(), when: now.addingTimeInterval(-1))
        let separate = recording("third-file", id: "22222222-2222-4222-8222-222222222222", when: now)
        #expect(Set(ChatNavigation.recordings([duplicate, original, separate], representedBy: []).map(\.id)) == ["first-file", "third-file"])
        let live = AgentProcess(
            id: "process", pid: 20, name: "Codex", vendor: .codex, sourceKind: .desktopApp, sourceBadge: "",
            activityState: .idle, cpuPercent: 0, memoryMB: 0, elapsedTime: "", commandLine: "",
            bundleIdentifier: "com.openai.codex", workingDirectory: nil, browserName: nil, tabURL: nil,
            linkedSession: original
        )
        #expect(ChatNavigation.recordings([duplicate, separate, original], representedBy: [live]).map(\.id) == ["third-file"])
    }

    @Test func exactRoutesRejectMissingIdentityAndDoNotResumeLatest() {
        #expect(ChatNavigation.codexURL(sessionID: "new") == nil)
        #expect(ChatNavigation.codexURL(sessionID: "11111111-1111-4111-8111-111111111111")?.absoluteString == "codex://threads/11111111-1111-4111-8111-111111111111")
        #expect(ChatNavigation.ttyPath("ttys004") == "/dev/ttys004")
        #expect(ChatNavigation.ttyPath("??") == nil)
        #expect(ChatNavigation.ttyPath("/dev/../ttys004") == nil)
        #expect(!recording("unknown", id: nil, when: Date()).canResumeCLI)
    }

    @Test func claudeDesktopLinkUsesMappedIDAcrossWorkspacesRegardlessOfTitle() throws {
        try withDirectory { directory in
            let cli = "11111111-1111-4111-8111-111111111111"
            let desktop = "local_22222222-2222-4222-8222-222222222222"
            let other = "local_33333333-3333-4333-8333-333333333333"
            try writeClaudeMetadata(directory, workspace: "one", desktop: desktop, cli: cli)
            try writeClaudeMetadata(directory, workspace: "two", desktop: other, cli: "44444444-4444-4444-8444-444444444444")
            let url = try ClaudeDesktopSessions.link(for: cli, in: directory)
            #expect(url.absoluteString == "claude://claude.ai/epitaxy/\(desktop)")
            expectFailure("연결된 대화 ID") { _ = try ClaudeDesktopSessions.link(for: "22222222-2222-4222-8222-222222222222", in: directory) }
        }
    }

    @Test func claudeDesktopLinkRejectsAmbiguousAndInvalidMetadata() throws {
        try withDirectory { directory in
            let cli = "11111111-1111-4111-8111-111111111111"
            try writeClaudeMetadata(directory, workspace: "one", desktop: "local_invalid", cli: cli)
            expectFailure("연결된 대화 ID") { _ = try ClaudeDesktopSessions.link(for: cli, in: directory) }
            expectFailure("세션 ID") { _ = try ClaudeDesktopSessions.link(for: nil, in: directory) }
            try writeClaudeMetadata(directory, workspace: "one", desktop: "local_22222222-2222-4222-8222-222222222222", cli: cli)
            try writeClaudeMetadata(directory, workspace: "two", desktop: "local_33333333-3333-4333-8333-333333333333", cli: cli)
            expectFailure("여러 데스크톱 대화") { _ = try ClaudeDesktopSessions.link(for: cli, in: directory) }
        }
    }

    private func writeClaudeMetadata(_ root: URL, workspace: String, desktop: String, cli: String) throws {
        let path = root.appendingPathComponent("account").appendingPathComponent(workspace)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let record = ["sessionId": desktop, "cliSessionId": cli, "title": "Same title"]
        try JSONEncoder().encode(record).write(to: path.appendingPathComponent("\(desktop).json"))
    }

    private func recording(_ file: String, id: String?, when: Date) -> DetectedLocalSession {
        DetectedLocalSession(id: file, vendor: .codex, title: "Same title", projectName: "repo",
                             lastPrompt: "Question", path: "/tmp", modifiedAt: when, sessionId: id)
    }
}
