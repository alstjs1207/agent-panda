import Foundation
import Testing
@testable import AgentDock

struct HUDActivityTests {
    @Test func highCPUWithoutASessionSignalStaysUnknown() {
        let process = AgentProcess(id: "unknown", pid: 1234, name: "Codex", vendor: .codex, sourceKind: .desktopApp,
            sourceBadge: "", activityState: .unknown, cpuPercent: 99, memoryMB: 100, elapsedTime: "",
            commandLine: "", bundleIdentifier: nil, workingDirectory: nil, browserName: nil, tabURL: nil)
        #expect(HUDActivityState.resolve(process: process) == .unknown)
    }

    @Test func idleAndMissingProcessesDoNotBecomeCompleted() {
        #expect(HUDActivityState.resolve(process: process(.idle)) == .idle)
        #expect(HUDActivityState.resolve(process: nil) == .offline)
    }

    @Test func visibleConversationControlsItsOwnMotion() {
        let working = process(.working)
        let completed = process(.completed)
        #expect(HUDActivityState.resolve(process: working) == .working)
        #expect(HUDActivityState.resolve(process: completed) == .completed)
        #expect(HUDActivityState.resolve(process: process(.waiting)) == .waiting)
        #expect(HUDActivityState.resolve(process: process(.interrupted)) == .interrupted)
        #expect(HUDActivityState.resolve(process: process(.failed)) == .failed)
    }

    private func process(_ state: AgentActivityState) -> AgentProcess {
        AgentProcess(id: state.rawValue, pid: 1234, name: "Codex", vendor: .codex, sourceKind: .cli,
                     sourceBadge: "CLI", activityState: state, cpuPercent: 0, memoryMB: 0,
                     elapsedTime: "", commandLine: "", bundleIdentifier: nil, workingDirectory: nil,
                     browserName: nil, tabURL: nil)
    }
}
