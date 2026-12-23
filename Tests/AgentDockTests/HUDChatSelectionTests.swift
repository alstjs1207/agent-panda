import Foundation
import Testing
@testable import AgentDock

struct HUDChatSelectionTests {
    @Test func selectsOnlyTheLatestChatEvenIfAnOlderChatIsWorking() {
        let old = process("old", activity: .working, timestamp: 100)
        let recent = process("recent", activity: .idle, timestamp: 200)
        #expect(HUDChatSelection.latest(in: [old, recent])?.id == recent.id)
        #expect(HUDChatSelection.latest(in: [recent, old])?.id == recent.id)
    }

    @Test func exactConversationUpdateCountsAsRecentActivity() {
        var updated = process("updated", activity: .idle, timestamp: 100)
        updated.linkedSession = session(timestamp: 300)
        updated.isLinkedToLiveSession = true
        let other = process("other", activity: .idle, timestamp: 200)
        #expect(HUDChatSelection.latest(in: [other, updated])?.id == updated.id)

        updated.isLinkedToLiveSession = false
        #expect(HUDChatSelection.latest(in: [other, updated])?.id == other.id)
    }

    @Test func emptyAndTiedListsHaveStableResults() {
        #expect(HUDChatSelection.latest(in: []) == nil)
        let first = process("a", activity: .idle, timestamp: 100)
        let second = process("b", activity: .idle, timestamp: 100)
        #expect(HUDChatSelection.latest(in: [first, second])?.id == HUDChatSelection.latest(in: [second, first])?.id)
    }

    private func session(timestamp: TimeInterval) -> DetectedLocalSession {
        DetectedLocalSession(id: "session", vendor: .codex, title: "최근 대화", projectName: "",
                             lastPrompt: nil, path: "/tmp", modifiedAt: Date(timeIntervalSince1970: timestamp))
    }

    private func process(_ id: String, activity: AgentActivityState, timestamp: TimeInterval) -> AgentProcess {
        AgentProcess(id: id, pid: 1234, name: "Codex", vendor: .codex, sourceKind: .cli,
                     sourceBadge: "CLI", activityState: activity, cpuPercent: 0, memoryMB: 0,
                     elapsedTime: "", commandLine: "", bundleIdentifier: nil, workingDirectory: nil,
                     browserName: nil, tabURL: nil, chatTopic: id,
                     lastActiveAt: Date(timeIntervalSince1970: timestamp))
    }
}
