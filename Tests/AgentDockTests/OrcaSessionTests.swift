import Foundation
import Testing
@testable import AgentDock

struct OrcaSessionTests {
    @Test func decodesOnlyLocalCodexSessionsAndDoesNotReadAssistantText() throws {
        let rows = [row(id: first, state: "working"), row(id: second, state: "done"),
                    row(id: third, state: "working", agent: "claude"),
                    row(id: fourth, state: "working", host: "remote"),
                    row(id: "bad-id", state: "working")]
        let sessions = try OrcaSessionReader.decode(envelope(rows))
        #expect(sessions.map(\.orcaSessionId) == [first, second])
        var store = OrcaSessionStore()
        store.accept(sessions, host: host, now: now)
        let process = try #require(store.processes.first)
        #expect(store.processes.count == 1)
        #expect(process.vendor == .orca)
        #expect(process.name == "Orca")
        #expect(process.sourceBadge == "Orca · Codex")
        #expect(process.chatTurn.isEmpty)
        #expect(process.activityState == .working)
        #expect(process.cpuPercent == 0)
    }

    @Test func failuresTruncationAndMalformedResponsesAreNotEmptySnapshots() throws {
        for bytes in [try JSONSerialization.data(withJSONObject: ["ok": false]),
                      try envelope([], truncated: true), Data("not json".utf8)] {
            do {
                _ = try OrcaSessionReader.decode(bytes)
                Issue.record("An unavailable snapshot must throw instead of clearing live sessions")
            } catch {}
        }
        #expect(try OrcaSessionReader.decode(envelope([])).isEmpty)
    }

    @Test func fiveSecondScheduleDoesNotOverlapOrDoubleThePollingInterval() {
        var schedule = OrcaPollingSchedule()
        let allowed1 = schedule.begin(now: now)
        #expect(allowed1)
        let allowed2 = schedule.begin(now: now.addingTimeInterval(10))
        #expect(!allowed2)
        schedule.finish(succeeded: true, now: now.addingTimeInterval(0.2))
        let allowed3 = schedule.begin(now: now.addingTimeInterval(4.9))
        #expect(!allowed3)
        let allowed4 = schedule.begin(now: now.addingTimeInterval(5))
        #expect(allowed4)
        schedule.finish(succeeded: true, now: now.addingTimeInterval(5.2))
        let allowed5 = schedule.begin(now: now.addingTimeInterval(10))
        #expect(allowed5)
    }

    @Test func connectionFailuresBackOffAndHostStopDoesNotAllowOverlappingQueries() {
        var schedule = OrcaPollingSchedule()
        let allowed6 = schedule.begin(now: now)
        #expect(allowed6)
        schedule.finish(succeeded: false, now: now)
        let allowed7 = schedule.begin(now: now.addingTimeInterval(5))
        #expect(!allowed7)
        let allowed8 = schedule.begin(now: now.addingTimeInterval(15))
        #expect(allowed8)
        schedule.finish(succeeded: false, now: now.addingTimeInterval(15))
        let allowed9 = schedule.begin(now: now.addingTimeInterval(44))
        #expect(!allowed9)
        let allowed10 = schedule.begin(now: now.addingTimeInterval(45))
        #expect(allowed10)
        schedule.hostStopped()
        let allowed11 = schedule.begin(now: now.addingTimeInterval(100))
        #expect(!allowed11)
        schedule.finish(succeeded: true, now: now.addingTimeInterval(100))
        let allowed12 = schedule.begin(now: now.addingTimeInterval(100))
        #expect(allowed12)
    }

    @Test func completionIsObservedOnceAndHistoricalDoneRowsStayHidden() throws {
        var store = OrcaSessionStore()
        store.accept(try sessions([row(id: first, state: "done")]), host: host, now: now)
        #expect(store.processes.isEmpty)
        store.accept(try sessions([row(id: first, state: "working")]), host: host, now: now)
        store.accept(try sessions([row(id: first, state: "done")]), host: host, now: now.addingTimeInterval(5))
        #expect(store.processes.first?.activityState == .completed)
        #expect(store.processes.first?.sessionActivity.updatedAt == now.addingTimeInterval(5))
        store.accept(try sessions([row(id: first, state: "done")]), host: host, now: now.addingTimeInterval(10))
        #expect(store.processes.first?.sessionActivity.updatedAt == now.addingTimeInterval(5))
        store.accept(try sessions([row(id: first, state: "done")]), host: host, now: now.addingTimeInterval(36))
        #expect(store.processes.isEmpty)
        store.accept(try sessions([row(id: first, state: "done")]), host: host, now: now.addingTimeInterval(41))
        #expect(store.processes.isEmpty)
    }

    @Test func outageStopsWorkingMotionAndValidClosureOrHostRestartClearsTheSession() throws {
        var store = OrcaSessionStore()
        let working = try sessions([row(id: first, state: "working")])
        store.accept(working, host: host, now: now)
        store.markUnavailable()
        #expect(store.processes.first?.activityState == .unknown)
        store.accept(working, host: host, now: now.addingTimeInterval(20))
        #expect(store.processes.first?.activityState == .working)
        store.accept([], host: host, now: now.addingTimeInterval(25))
        #expect(store.processes.isEmpty)
        store.accept(working, host: host, now: now.addingTimeInterval(30))
        let restarted = OrcaHost(pid: 6000, bundleIdentifier: host.bundleIdentifier)
        store.accept(try sessions([row(id: first, state: "done")]), host: restarted, now: now.addingTimeInterval(35))
        #expect(store.processes.isEmpty)
        store.accept(working, host: restarted, now: now.addingTimeInterval(40))
        store.clear()
        #expect(store.processes.isEmpty)
    }

    @Test func HUDShowsOrcaAndOnlyItsLatestActiveTitle() throws {
        var store = OrcaSessionStore()
        store.accept(try sessions([row(id: first, state: "working", updatedAt: 980_000, title: "이전 작업"),
                                   row(id: second, state: "working", updatedAt: 990_000, title: "최근 Orca 작업")]), host: host, now: now)
        let selected = HUDVendorSelection.select(processes: store.processes, now: now)
        #expect(selected.count == 1)
        #expect(selected.first?.vendor.rawValue == "Orca")
        #expect(selected.first?.selected.displayTitle == "최근 Orca 작업")
        #expect(selected.first?.procs.count == 2)
        #expect(selected.first?.selected.activitySessionKey == "orca:\(second)")
        let existingCodex = AgentProcess(id: "native-codex", pid: 7000, name: "Codex", vendor: .codex,
            sourceKind: .desktopApp, sourceBadge: "", activityState: .working, cpuPercent: 0, memoryMB: 0,
            elapsedTime: "", commandLine: "", bundleIdentifier: nil, workingDirectory: nil, browserName: nil, tabURL: nil,
            lastActiveAt: now)
        #expect(Set(HUDVendorSelection.select(processes: store.processes + [existingCodex], now: now).map(\.vendor)) == [.codex, .orca])
    }

    @Test func explicitMissingCLIIsNotReplacedByAnotherBuild() {
        #expect(OrcaSessionReader.resolveExecutable(environment: ["ORCA_CLI_COMMAND": "/missing/orca", "PATH": "/opt/homebrew/bin"]) == nil)
    }

    @Test func readerUsesOneReadOnlyMetadataCommandAndWorksWithFinderEnvironment() throws {
        try withFakeCLI { cli, response, calls in
            try envelope([row(id: first, state: "working")]).write(to: response)
            let decoded = try OrcaSessionReader.read(executable: cli.path)
            #expect(decoded.count == 1)
            #expect(try String(contentsOf: calls, encoding: .utf8) == "agent list --json\n")
        }
    }

    @Test func unavailableOrcaCommandHasABoundedTimeout() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cli = directory.appendingPathComponent("slow-orca")
        try Data("#!/bin/sh\nexec /bin/sleep 10\n".utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        let started = Date()
        do {
            _ = try OrcaSessionReader.read(executable: cli.path)
            Issue.record("The slow command should time out")
        } catch {}
        #expect(Date().timeIntervalSince(started) < 6)
    }

    private var now: Date { Date(timeIntervalSince1970: 1000) }
    private var host: OrcaHost { OrcaHost(pid: 5000, bundleIdentifier: "com.stablyai.orca") }
    private var first: String { "00000000-0000-4000-8000-000000000001" }
    private var second: String { "00000000-0000-4000-8000-000000000002" }
    private var third: String { "00000000-0000-4000-8000-000000000003" }
    private var fourth: String { "00000000-0000-4000-8000-000000000004" }

    private func row(id: String, state: String, agent: String = "codex", host: String = "local",
                     updatedAt: Double = 990_000, title: String = "Orca 작업") -> [String: Any] {
        ["orcaSessionId": id, "kind": "chat", "agent": agent, "state": state, "hostId": host,
         "updatedAt": updatedAt, "title": title, "workspace": "프로젝트", "lastAssistantMessage": "사용하지 않을 본문"]
    }
    private func envelope(_ rows: [[String: Any]], truncated: Bool = false) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["ok": true, "result": ["agents": rows, "truncated": truncated]])
    }
    private func sessions(_ rows: [[String: Any]]) throws -> [OrcaSession] { try OrcaSessionReader.decode(envelope(rows)) }
    private func withFakeCLI(_ run: (URL, URL, URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Orca CLI " + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cli = directory.appendingPathComponent("orca")
        let response = directory.appendingPathComponent("response.json")
        let calls = directory.appendingPathComponent("calls.txt")
        let script = "#!/bin/sh\nprintf '%s\\n' \"$*\" >> '\(calls.path)'\n/bin/cat '\(response.path)'\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        try run(cli, response, calls)
    }
}
