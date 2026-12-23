import Foundation
import SwiftUI

struct PersistedState: Codable {
    var apps: [ManagedApp]
    var sessions: [ChatSession]
    var prompts: [PromptSnippet]
    var workspaces: [WorkspaceGroup]

    init(apps: [ManagedApp], sessions: [ChatSession], prompts: [PromptSnippet], workspaces: [WorkspaceGroup]) {
        self.apps = apps
        self.sessions = sessions
        self.prompts = prompts
        self.workspaces = workspaces
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        apps = try values.decode([ManagedApp].self, forKey: .apps)
        sessions = try values.decode([ChatSession].self, forKey: .sessions)
        prompts = try values.decodeIfPresent([PromptSnippet].self, forKey: .prompts) ?? PromptSnippet.defaults
        workspaces = try values.decode([WorkspaceGroup].self, forKey: .workspaces)
    }
}

@MainActor
final class DataStore: ObservableObject {
    static let shortcutSlots = 1...9

    @Published var apps: [ManagedApp] = []
    @Published var sessions: [ChatSession] = []
    @Published var prompts: [PromptSnippet] = []
    @Published var workspaces: [WorkspaceGroup] = []
    @Published private(set) var persistenceError: String?
    @Published private(set) var isSaveBlocked = false
    @Published var appLaunchError: String?

    private let storeURL: URL
    private let legacyURL: URL?
    private var lastSavedData: Data?
    private var tickTimer: Timer?

    convenience init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AgentDock", isDirectory: true)
        self.init(storeURL: dir.appendingPathComponent("store_v3.json"), legacyURL: dir.appendingPathComponent("store.json"))
    }

    init(storeURL: URL, legacyURL: URL? = nil, startTimer: Bool = true) {
        self.storeURL = storeURL
        self.legacyURL = legacyURL
        load()
        if startTimer { startSessionTimer() }
    }

    deinit { tickTimer?.invalidate() }

    private func startSessionTimer() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                for idx in self.sessions.indices where self.sessions[idx].status == .running {
                    self.sessions[idx].elapsedSeconds += 1
                }
            }
        }
    }

    func load() {
        do {
            let data = try readIfPresent(storeURL)
            let legacyData = try data == nil ? legacyURL.flatMap { try readIfPresent($0) } : nil
            let state = try (data ?? legacyData).map { try JSONDecoder().decode(PersistedState.self, from: $0) } ?? Self.defaults
            apps = state.apps
            sessions = state.sessions
            prompts = state.prompts
            workspaces = state.workspaces
            lastSavedData = data
            isSaveBlocked = false
            persistenceError = nil

            var migrated = false
            for index in apps.indices where apps[index].name.lowercased().contains("codex") {
                if ["cpu.fill", "apple.terminal.fill"].contains(apps[index].symbolName) {
                    apps[index].symbolName = "curlybraces"
                    apps[index].accentHex = "5B6CFF"
                    migrated = true
                }
            }
            if data == nil || migrated { save() }
        } catch {
            if apps.isEmpty && sessions.isEmpty && prompts.isEmpty && workspaces.isEmpty {
                let defaults = Self.defaults
                apps = defaults.apps
                prompts = defaults.prompts
                workspaces = defaults.workspaces
            }
            blockSaving("저장 파일을 읽을 수 없습니다. \(error.localizedDescription)")
        }
    }

    func save() {
        guard !isSaveBlocked else { return }
        do {
            guard try readIfPresent(storeURL) == lastSavedData else {
                blockSaving("저장 파일이 다른 곳에서 변경되었습니다.")
                return
            }
        } catch {
            blockSaving("저장 파일을 확인할 수 없습니다. \(error.localizedDescription)")
            return
        }

        let state = PersistedState(apps: apps, sessions: sessions, prompts: prompts, workspaces: workspaces)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(state)
            try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: storeURL, options: lastSavedData == nil ? .withoutOverwriting : .atomic)
            lastSavedData = data
            persistenceError = nil
        } catch {
            persistenceError = "변경 사항을 저장하지 못했습니다. \(error.localizedDescription)"
        }
    }

    private func readIfPresent(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain
            && [NSFileReadNoSuchFileError, NSFileNoSuchFileError].contains(error.code) {
            return nil
        }
    }

    private func blockSaving(_ reason: String) {
        isSaveBlocked = true
        persistenceError = "\(reason) 원본을 보호하기 위해 변경 사항은 현재 창에만 유지됩니다."
    }

    private static var defaults: PersistedState {
        let apps = ManagedApp.defaults
        return PersistedState(apps: apps, sessions: [], prompts: PromptSnippet.defaults, workspaces: [
            WorkspaceGroup(name: "AI 개발 모드", description: "Claude + Codex + Aside 일괄 실행", iconName: "hammer.fill", accentHex: "6366F1", appIDs: apps.filter { ["Claude", "Codex", "Aside"].contains($0.name) }.map(\.id)),
            WorkspaceGroup(name: "리서치 & 데일리", description: "Gemini + Aside + Ego Lite 일괄 실행", iconName: "sparkles.rectangle.stack.fill", accentHex: "4285F4", appIDs: apps.filter { ["Gemini", "Aside", "Ego Lite"].contains($0.name) }.map(\.id))
        ])
    }

    func quickAddMacApp(name: String, path: String, bundleId: String?) {
        guard !apps.contains(where: { $0.name.lowercased() == name.lowercased() }) else { return }
        let nextShortcut = (1...9).first { idx in !apps.contains(where: { $0.shortcutIndex == idx }) }
        apps.append(ManagedApp(
            name: name, subtitle: "등록된 Mac 앱", category: .productivity, launchKind: .macApp,
            target: bundleId ?? name, appPath: path, processKeywords: [name.lowercased()],
            symbolName: "app.dashed", accentHex: "6366F1", isPinned: true, shortcutIndex: nextShortcut
        ))
        save()
    }

    func quickAddTarget(name: String, target: String) {
        let url = AppLaunchKind.webURL(for: target)
        let isURL = url != nil
        let nextShortcut = (1...9).first { idx in !apps.contains(where: { $0.shortcutIndex == idx }) }
        apps.append(ManagedApp(
            name: name, subtitle: isURL ? "웹 앱 바로가기" : "CLI 명령어", category: isURL ? .productivity : .aiAgent,
            launchKind: isURL ? .webApp : .cliCommand, target: url?.absoluteString ?? target, appPath: nil,
            processKeywords: [name.lowercased()], symbolName: isURL ? "globe" : "terminal.fill",
            accentHex: "6366F1", isPinned: true, shortcutIndex: nextShortcut
        ))
        save()
    }

    func recordLaunch(_ app: ManagedApp) {
        appLaunchError = nil
        if let idx = apps.firstIndex(where: { $0.id == app.id }) {
            apps[idx].launchCount += 1
            apps[idx].lastLaunchedAt = Date()
            save()
        }
        AppLauncher.launch(app) { [weak self] message in self?.appLaunchError = message }
    }

    func launchAppByShortcut(_ number: Int) {
        if let app = shortcutApp(at: number) {
            recordLaunch(app)
        }
    }

    func shortcutApp(at slot: Int) -> ManagedApp? {
        guard Self.shortcutSlots.contains(slot) else { return nil }
        return apps.first { $0.shortcutIndex == slot }
    }

    func assignShortcut(_ slot: Int, to appID: UUID) {
        guard Self.shortcutSlots.contains(slot), let index = apps.firstIndex(where: { $0.id == appID }) else { return }
        updateShortcut(at: index, to: slot, pin: true)
    }

    func moveShortcut(_ appID: UUID, from source: Int, to destination: Int) {
        guard Self.shortcutSlots.contains(source), Self.shortcutSlots.contains(destination), source != destination,
              let index = apps.firstIndex(where: { $0.id == appID && $0.shortcutIndex == source }) else { return }
        updateShortcut(at: index, to: destination, pin: false)
    }

    private func updateShortcut(at index: Int, to slot: Int, pin: Bool) {
        var updated = apps
        if let occupant = apps.indices.first(where: { $0 != index && apps[$0].shortcutIndex == slot }) {
            updated[occupant].shortcutIndex = apps[index].shortcutIndex
        }
        updated[index].shortcutIndex = slot
        if pin { updated[index].isPinned = true }
        guard updated != apps else { return }
        apps = updated
        save()
    }

    func clearShortcut(_ slot: Int) {
        for idx in apps.indices where apps[idx].shortcutIndex == slot {
            apps[idx].shortcutIndex = nil
        }
        save()
    }

    func assignNewMacApp(toSlot slot: Int, name: String, path: String, bundleId: String?) {
        clearShortcut(slot)
        if let existingIdx = apps.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
            apps[existingIdx].appPath = path
            if let bid = bundleId { apps[existingIdx].target = bid }
            apps[existingIdx].shortcutIndex = slot
            apps[existingIdx].isPinned = true
        } else {
            apps.append(ManagedApp(
                name: name, subtitle: "단축키 덱 앱", category: .productivity, launchKind: .macApp,
                target: bundleId ?? name, appPath: path, processKeywords: [name.lowercased()],
                symbolName: "app.dashed", accentHex: "6366F1", isPinned: true, shortcutIndex: slot
            ))
        }
        save()
    }

    func assignNewTarget(toSlot slot: Int, name: String, target: String) {
        clearShortcut(slot)
        let url = AppLaunchKind.webURL(for: target)
        let isURL = url != nil
        apps.append(ManagedApp(
            name: name, subtitle: isURL ? "웹 앱 바로가기" : "CLI 명령어", category: isURL ? .productivity : .aiAgent,
            launchKind: isURL ? .webApp : .cliCommand, target: url?.absoluteString ?? target, appPath: nil,
            processKeywords: [name.lowercased()], symbolName: isURL ? "globe" : "terminal.fill",
            accentHex: "6366F1", isPinned: true, shortcutIndex: slot
        ))
        save()
    }

    func togglePin(_ app: ManagedApp) {
        if let idx = apps.firstIndex(where: { $0.id == app.id }) { apps[idx].isPinned.toggle(); save() }
    }

    func deleteApp(_ app: ManagedApp) { apps.removeAll { $0.id == app.id }; save() }
    func addSession(_ s: ChatSession) { sessions.insert(s, at: 0); save() }
    func setSessionStatus(_ s: ChatSession, status: ChatSessionStatus) {
        if let idx = sessions.firstIndex(where: { $0.id == s.id }) { sessions[idx].status = status; sessions[idx].updatedAt = Date(); save() }
    }
    func deleteSession(_ s: ChatSession) { sessions.removeAll { $0.id == s.id }; save() }
    func addPrompt(_ p: PromptSnippet) { prompts.insert(p, at: 0); save() }
    func deletePrompt(_ p: PromptSnippet) { prompts.removeAll { $0.id == p.id }; save() }
    func launchWorkspace(_ w: WorkspaceGroup) { apps.filter { w.appIDs.contains($0.id) }.forEach { recordLaunch($0) } }
}
