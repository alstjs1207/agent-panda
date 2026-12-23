import Foundation
import Testing
@testable import AgentDock

struct HUDVendorSelectionTests {
    @Test func inactiveVendorIsReplacedWithoutMovingTheOtherRows() {
        let processes = [process(.gemini, .idle), process(.codex, .working), process(.claude, .waiting), process(.cursor, .working)]
        let selected = HUDVendorSelection.select(processes: processes, previousOrder: [.gemini, .codex, .claude], now: now)
        #expect(selected.map(\.vendor) == [.cursor, .codex, .claude])
    }

    @Test func onlyOneLatestActiveConversationPerVendorControlsTitleAndMotion() {
        let old = process(.codex, .working, age: 20)
        var latest = process(.codex, .waiting, age: 2)
        latest.id = "latest"
        var completed = process(.codex, .completed, age: 0)
        completed.id = "other-completion"
        let selected = HUDVendorSelection.select(processes: [old, latest, completed], now: now)
        #expect(selected.count == 1)
        #expect(selected.first?.selected.id == "latest")
        #expect(HUDActivityState.resolve(process: selected.first?.selected) == .waiting)
    }

    @Test func unknownIsRetainedButCannotDisplaceConfirmedWork() {
        let unknown = process(.gemini, .unknown)
        let active = [process(.codex, .working), process(.claude, .working), process(.cursor, .working)]
        #expect(!HUDVendorSelection.select(processes: [unknown] + active, previousOrder: [.gemini], now: now).contains { $0.vendor == .gemini })
        #expect(HUDVendorSelection.select(processes: [unknown, active[0]], now: now).count == 2)
    }

    @Test func completionIsBriefAndEmptySlotsAreNotFilledWithIdleAgents() {
        #expect(HUDVendorSelection.select(processes: [process(.codex, .completed, age: 29)], now: now).count == 1)
        #expect(HUDVendorSelection.select(processes: [process(.codex, .completed, age: 31), process(.gemini, .idle)], now: now).isEmpty)
        #expect(HUDVendorSelection.select(processes: [process(.codex, .working)], now: now).count == 1)
        #expect(HUDVendorSelection.select(processes: [], now: now).isEmpty)
    }

    @Test func oldOrForeignRecordingsCannotBecomeLiveDesktopSessions() {
        let host = process(.codex, .unknown)
        let current = session("current", started: now.addingTimeInterval(-20))
        let old = session("old", started: now.addingTimeInterval(-200))
        var cli = session("cli", started: now.addingTimeInterval(-10))
        cli.isDesktopRecording = false
        let expanded = SessionActivityResolver.hudProcesses([host], sessions: [current, old, cli], now: now)
        #expect(expanded.compactMap(\.linkedSession).map(\.sessionId) == [current.sessionId])
        #expect(SessionActivityResolver.hudProcesses([], sessions: [current], now: now).isEmpty)
    }

    @Test func resumedOldTranscriptDoesNotReviveWorkFromBeforeTheProcessStarted() {
        let host = process(.codex, .unknown)
        let abandoned = session("abandoned", started: now.addingTimeInterval(-200))
        let live = session("live", started: now.addingTimeInterval(-20))
        #expect(SessionActivityResolver.apply(abandoned, to: host, now: now).activityState == .unknown)
        #expect(SessionActivityResolver.apply(live, to: host, now: now).activityState == .working)
    }

    private var now: Date { Date(timeIntervalSince1970: 1000) }
    private func process(_ vendor: AgentVendor, _ state: AgentActivityState, age: Double = 0) -> AgentProcess {
        let date = now.addingTimeInterval(-age)
        return AgentProcess(id: vendor.rawValue, pid: 1234, name: vendor.rawValue, vendor: vendor, sourceKind: .desktopApp,
            sourceBadge: "", activityState: state, cpuPercent: 0, memoryMB: 0, elapsedTime: "100",
            commandLine: "", bundleIdentifier: nil, workingDirectory: nil, browserName: nil, tabURL: nil,
            chatTopic: "채팅", elapsedSeconds: 100, lastActiveAt: date,
            sessionActivity: SessionActivity(state: state, updatedAt: date, startedAt: date))
    }
    private func session(_ id: String, started: Date) -> DetectedLocalSession {
        DetectedLocalSession(id: id, vendor: .codex, title: id, projectName: "", lastPrompt: nil, path: "/tmp",
            modifiedAt: now, sessionId: id, isDesktopRecording: true,
            activity: SessionActivity(state: .working, updatedAt: now, startedAt: started, turnID: id))
    }
}
