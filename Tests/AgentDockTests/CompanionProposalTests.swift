import Foundation
import Testing
@testable import AgentDock

struct CompanionProposalTests {
    @Test func asksOnceForObservedWaitAndInvalidatesWhenStateChanges() throws {
        var detector = CompanionProposalDetector()
        #expect(detector.observe([process("chat-a", .working, 100)], now: date(100)).isEmpty)
        let proposal = try #require(detector.observe([process("chat-a", .waiting, 110)], now: date(110)).first)
        #expect(proposal.kind == .waiting)
        #expect(proposal.matches(process("chat-a", .waiting, 110)))
        #expect(!proposal.matches(process("chat-a", .working, 120)))
        #expect(!proposal.matches(process("chat-a", .waiting, 120)))
        #expect(detector.observe([process("chat-a", .waiting, 110)], now: date(111)).isEmpty)
    }

    @Test func historicalAndUncertainStatesNeverCreateQuestions() {
        var detector = CompanionProposalDetector()
        #expect(detector.observe([process("old", .completed, 90)], now: date(100)).isEmpty)
        #expect(detector.observe([process("old", .unknown, 100)], now: date(101)).isEmpty)
        #expect(detector.observe([process("old", .completed, 110)], now: date(110)).isEmpty)
        #expect(detector.observe([process("new", .working, 120)], now: date(120)).isEmpty)
        #expect(detector.observe([process("new", .unknown, 130)], now: date(130)).isEmpty)
        #expect(detector.observe([process("new", .failed, 140)], now: date(140)).isEmpty)
    }

    @Test func terminalQuestionsRequireTheSameObservedSession() throws {
        var detector = CompanionProposalDetector()
        _ = detector.observe([process("chat-a", .working, 100)], now: date(100))
        #expect(detector.observe([process("chat-b", .completed, 110)], now: date(110)).isEmpty)
        _ = detector.observe([process("chat-b", .working, 120)], now: date(120))
        let completed = try #require(detector.observe([process("chat-b", .completed, 130)], now: date(130)).first)
        #expect(completed.kind == .completed)
        #expect(completed.sessionKey == "chat-b")
        #expect(completed.expiresAt == date(430))
        #expect(detector.observe([process("chat-b", .completed, 130)], now: date(131)).isEmpty)
    }

    @Test func interruptedAndFailedGetDistinctQuestions() throws {
        var detector = CompanionProposalDetector()
        _ = detector.observe([process("a", .working, 100), process("b", .waiting, 100)], now: date(100))
        let proposals = detector.observe([process("a", .failed, 110), process("b", .interrupted, 110)], now: date(110))
        #expect(Set(proposals.map(\.kind)) == [.failed, .interrupted])
    }

    private func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

    private func process(_ key: String, _ state: AgentActivityState, _ seconds: TimeInterval) -> AgentProcess {
        AgentProcess(id: "process-\(key)", pid: 777, name: "Codex", vendor: .codex,
            sourceKind: .desktopApp, sourceBadge: "데스크탑 앱", activityState: state,
            cpuPercent: 0, memoryMB: 0, elapsedTime: "", commandLine: "",
            bundleIdentifier: "com.openai.codex", workingDirectory: nil, browserName: nil, tabURL: nil,
            chatTopic: "테스트 대화", lastActiveAt: date(seconds),
            sessionActivity: SessionActivity(state: state, updatedAt: date(seconds)), activitySessionKey: key)
    }
}
