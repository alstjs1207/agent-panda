import AppKit
import CoreGraphics
import Foundation

private enum MonitorCache {
    static let lock = NSLock()
    nonisolated(unsafe) static var localSessions: (items: [DetectedLocalSession], timestamp: Date)? = nil
    nonisolated(unsafe) static var logPreviews: [String: (mtime: Date, preview: ChatLogPreview)] = [:]
    nonisolated(unsafe) static var geminiPreviews: [String: (mtime: Date, conversation: GeminiConversation)] = [:]
    nonisolated(unsafe) static var axWindowTitles: (titles: [String: String], timestamp: Date)? = nil
}

@MainActor
final class ProcessMonitor: ObservableObject {
    @Published var agentProcesses: [AgentProcess] = []
    @Published var detectedLocalSessions: [DetectedLocalSession] = []
    @Published var runningAppNamesLowercased: Set<String> = []
    @Published var runningAppBundleIDsLowercased: Set<String> = []
    @Published var runningMacAppsSnapshot: [(name: String, bundleId: String, path: String)] = []
    @Published var scanBrowserTabs: Bool = true
    @Published var browserAutomationHint: String? = nil
    @Published var navigationError: String?
    @Published private(set) var geminiPreviewHint: String?
    @Published private(set) var pendingWidgetReplies: Set<AgentVendor> = []
    @Published private(set) var companionEnabled = (UserDefaults.standard.object(forKey: "companionSuggestionsEnabled") as? Bool) ?? true
    @Published private(set) var companionProposals: [CompanionProposal] = []
    @Published private(set) var presentedCompanionProposal: CompanionProposal?
    private var widgetReplyObserver = WidgetReplyObserver()
    private var companionDetector = CompanionProposalDetector()
    private var companionHUDVisible = false
    private var lastAutomaticCompanionQuestionAt = Date.distantPast
    private var desktopAndCLI: [AgentProcess] = []
    private var webTabs: [AgentProcess] = []
    private var orcaStore = OrcaSessionStore()
    private var orcaSchedule = OrcaPollingSchedule()
    private let orcaExecutable = OrcaSessionReader.resolveExecutable()
    private var orcaTimer: Timer?
    private var geminiPreview: (pid: Int32, title: String, turn: ChatTurnPreview, activity: SessionActivity, questionID: String?)?
    @Published private var geminiAppQuota: AgentQuotaUsage?
    private var geminiQuotaPID: Int32?
    private var scanningBrowsers = false
    private var scanningGemini = false
    private var browserTimer: Timer?
    @Published var lastUpdated: Date = Date()
    @Published var isScanning: Bool = false
    @Published var tokenUsageByDays: [Int: [AgentVendor: AgentUsageMetrics]] = [:]
    @Published var quotaUsageByVendor: [AgentVendor: AgentQuotaUsage] = [:]
    @Published var selectedUsageDays: Int = 7
    @Published var isReloadingUsage: Bool = false

    private var timer: Timer?

    init() {
        refresh(force: true)
        refreshQuotaUsage(force: false)
        startPolling()
    }

    func usageMetrics(for days: Int) -> [AgentVendor: AgentUsageMetrics] {
        tokenUsageByDays[days] ?? [:]
    }

    func quotaUsage(for vendor: AgentVendor) -> AgentQuotaUsage {
        if vendor == .orca {
            return AgentQuotaUsage(vendor: .orca, windowLabel: "Orca 세션", shortWindow: "Codex",
                usedPercent: 0, resetDate: nil, isFiveHourWindow: false, isOfficialQuota: false)
        }
        if vendor == .gemini, let geminiAppQuota { return geminiAppQuota }
        if let existing = quotaUsageByVendor[vendor] { return existing }
        let isFiveHour = vendor == .gemini
        return AgentQuotaUsage(
            vendor: vendor,
            windowLabel: isFiveHour ? "5시간 한도" : "주간 한도",
            shortWindow: isFiveHour ? "5시간" : "주간",
            usedPercent: 0,
            resetDate: nil,
            isFiveHourWindow: isFiveHour,
            isOfficialQuota: false
        )
    }

    func refreshQuotaUsage(force: Bool = false) {
        guard !isReloadingUsage else { return }
        isReloadingUsage = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let parsed = AgentOrchestrator.parseLocalQuotaUsage(force: force)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.quotaUsageByVendor = parsed
                self.isReloadingUsage = false
            }
        }
    }

    func refreshTokenUsage(days: Int? = nil, force: Bool = false) {
        refreshQuotaUsage(force: force)
    }

    deinit {
        timer?.invalidate()
        browserTimer?.invalidate()
        orcaTimer?.invalidate()
    }

    var hudSessionProcesses: [AgentProcess] {
        SessionActivityResolver.hudProcesses(agentProcesses, sessions: detectedLocalSessions, now: lastUpdated)
    }

    func setCompanionEnabled(_ enabled: Bool) {
        guard companionEnabled != enabled else { return }
        companionEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "companionSuggestionsEnabled")
        companionDetector.reset()
        companionProposals = []
        presentedCompanionProposal = nil
    }

    func setCompanionHUDVisible(_ visible: Bool) {
        companionHUDVisible = visible
        if !visible { presentedCompanionProposal = nil }
    }

    func presentCompanionProposal(id: String) {
        guard companionEnabled, let proposal = companionProposals.first(where: { $0.id == id }) else { return }
        presentedCompanionProposal = proposal
    }

    func presentCompanionPreview(vendor: AgentVendor = .orca, kind: CompanionProposal.Kind = .completed) {
        presentedCompanionProposal = .preview(vendor: vendor, kind: kind)
    }

    func deferCompanionProposal(id: String) {
        if presentedCompanionProposal?.id == id { presentedCompanionProposal = nil }
    }

    func dismissCompanionProposal(id: String) {
        companionProposals.removeAll { $0.id == id }
        deferCompanionProposal(id: id)
    }

    @discardableResult
    func approveCompanionProposal(id: String) -> Bool {
        if presentedCompanionProposal?.id == id,
           presentedCompanionProposal?.isPreview == true {
            presentedCompanionProposal = nil
            return true
        }
        let now = Date()
        guard let proposal = companionProposals.first(where: { $0.id == id }),
              proposal.expiresAt > now,
              let process = hudSessionProcesses.first(where: proposal.matches) else {
            dismissCompanionProposal(id: id)
            navigationError = "대화 상태가 바뀌었습니다. 현재 목록을 확인해 주세요."
            return false
        }
        dismissCompanionProposal(id: id)
        focusProcess(process)
        return true
    }

    private func observeCompanion(now: Date = Date()) {
        let processes = hudSessionProcesses
        let proposals = companionDetector.observe(processes, now: now)
        let retained = companionProposals.filter { proposal in
            proposal.expiresAt > now && processes.contains(where: proposal.matches)
        }
        if !companionEnabled {
            if !companionProposals.isEmpty { companionProposals = [] }
            presentedCompanionProposal = nil
            return
        }
        let existing = Set(retained.map(\.id))
        let additions = proposals.filter { !existing.contains($0.id) }
        let updated = Array((retained + additions).sorted {
            if $0.kind.priority != $1.kind.priority { return $0.kind.priority < $1.kind.priority }
            return $0.createdAt > $1.createdAt
        }.prefix(8))
        if updated != companionProposals { companionProposals = updated }
        if let presentedCompanionProposal, !presentedCompanionProposal.isPreview,
           !updated.contains(presentedCompanionProposal) {
            self.presentedCompanionProposal = nil
        }
        if companionHUDVisible, presentedCompanionProposal == nil,
           now.timeIntervalSince(lastAutomaticCompanionQuestionAt) >= 30,
           let next = additions.first(where: { updated.contains($0) }) {
            presentedCompanionProposal = next
            lastAutomaticCompanionQuestionAt = now
        }
    }

    func startPolling(interval: TimeInterval = 2.0) {
        orcaTimer?.invalidate()
        orcaTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshOrcaSessions() }
        }
        refreshOrcaSessions()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: false) }
        }
        browserTimer?.invalidate()
        browserTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshBrowserTabs() }
        }
    }

    private func runningOrcaHost() -> OrcaHost? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.stablyai.orca").first,
              !app.isTerminated else { return nil }
        return OrcaHost(pid: app.processIdentifier, bundleIdentifier: "com.stablyai.orca", launchedAt: app.launchDate)
    }

    private func refreshOrcaSessions() {
        guard let host = runningOrcaHost() else {
            let hadSessions = !orcaStore.processes.isEmpty
            orcaStore.clear()
            orcaSchedule.hostStopped()
            if hadSessions { publishProcesses() }
            return
        }
        guard orcaSchedule.begin(now: Date()) else { return }
        guard let executable = orcaExecutable else {
            orcaSchedule.finish(succeeded: false, now: Date())
            orcaStore.markUnavailable()
            publishProcesses()
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try OrcaSessionReader.read(executable: executable) }
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.runningOrcaHost() == host else {
                    self.orcaStore.clear()
                    self.orcaSchedule.finish(succeeded: true, now: Date())
                    self.orcaSchedule.hostStopped()
                    self.publishProcesses()
                    return
                }
                switch result {
                case .success(let sessions):
                    self.orcaStore.accept(sessions, host: host, now: Date())
                    self.orcaSchedule.finish(succeeded: true, now: Date())
                case .failure:
                    self.orcaStore.markUnavailable()
                    self.orcaSchedule.finish(succeeded: false, now: Date())
                }
                self.publishProcesses()
            }
        }
    }

    func refresh(force: Bool = true) {
        if force { refreshBrowserTabs() }
        refreshGeminiPreview()
        guard !isScanning else { return }
        isScanning = true

        let workspaceApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular || $0.activationPolicy == .accessory
        }

        struct Snap: Sendable {
            let pid: Int32
            let name: String
            let bundleId: String?
            let bundlePath: String?
            let isRegular: Bool
        }

        let snapshots = workspaceApps.map {
            Snap(
                pid: $0.processIdentifier,
                name: $0.localizedName ?? "",
                bundleId: $0.bundleIdentifier,
                bundlePath: $0.bundleURL?.path,
                isRegular: $0.activationPolicy == .regular
            )
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let previousProcesses = Dictionary(uniqueKeysWithValues: agentProcesses.map { ($0.id, $0) })

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let psMap = Self.parsePS(lines: Self.runCommand("/bin/ps", ["-axo", "pid=,ppid=,pcpu=,rss=,etime=,tty=,comm=,args="]).stdout)
            let windowTitlesByPID = Self.collectWindowTitlesByPID()
            let visibleWindowPIDs = Self.collectVisibleWindowPIDs()
            // Short polling with per-file mtime caching keeps lifecycle changes responsive.
            let localSessions = Self.scanLocalCLISessionsCached(force: force)

            // 데스크탑 AI 앱 중 CGWindow 제목이 비어 있으면 System Events로 front window 제목 보완 (15초 캐시)
            let aiDesktopNames = snapshots.compactMap { app -> String? in
                guard app.pid != myPID, visibleWindowPIDs.contains(app.pid) else { return nil }
                let lowerName = app.name.lowercased()
                let lowerPath = (app.bundlePath ?? "").lowercased()
                if Self.isIgnoredDesktopHelper(name: lowerName, path: lowerPath) { return nil }
                let combined = "\(lowerName) \((app.bundleId ?? "").lowercased()) \(lowerPath)"
                guard !combined.contains("agentdock"), Self.matchDesktopVendor(combined) != nil else { return nil }
                return app.name.isEmpty ? nil : app.name
            }
            let axTitlesByName = Self.fetchFrontWindowTitlesCached(appNames: aiDesktopNames, force: force)

            var detected: [AgentProcess] = []
            var seenPIDs = Set<Int32>()
            var desktopPIDByVendor: [AgentVendor: Set<Int32>] = [:]

            // 1. Real Desktop AI Apps & PWAs from NSWorkspace (실제 창이 있는 regular/accessory AI 앱 포함, 헬퍼 제외)
            for app in snapshots where app.pid != myPID {
                let lowerName = app.name.lowercased()
                let lowerBundle = (app.bundleId ?? "").lowercased()
                let lowerPath = (app.bundlePath ?? "").lowercased()
                if lowerName.contains("agentdock") || lowerBundle.contains("agentdock") { continue }
                if Self.isIgnoredDesktopHelper(name: lowerName, path: lowerPath) { continue }
                if !visibleWindowPIDs.contains(app.pid) { continue }

                let combined = "\(lowerName) \(lowerBundle) \(lowerPath)"
                if let vendor = Self.matchDesktopVendor(combined) {
                    let stats = psMap[app.pid]
                    let cpu = stats?.cpu ?? 0
                    let isPWA = lowerPath.contains("chrome apps") || lowerPath.contains("edge apps") || lowerPath.contains("brave") || lowerBundle.contains("webapp") || lowerBundle.contains("chrome.app")
                    let direct = app.bundleId == GeminiDesktopChat.bundleID
                        ? GeminiDesktopChat.frontChatTitle(pid: app.pid)
                        : DesktopChatAccessibility.frontWindowTitle(pid: app.pid)
                    let titles = [windowTitlesByPID[app.pid], direct, axTitlesByName[app.name]]
                    let resolvedTitle = titles.lazy.compactMap { raw -> (raw: String, cleaned: String)? in
                        guard let raw, let cleaned = Self.cleanChatTitle(raw, vendor: vendor) else { return nil }
                        return (raw, cleaned)
                    }.first
                    let cleanedTopic = resolvedTitle?.cleaned
                    let rawTarget = resolvedTitle?.raw ?? direct ?? windowTitlesByPID[app.pid] ?? axTitlesByName[app.name]
                    let chatMatch = ChatActivityLink.desktop(vendor: vendor, windowTitle: cleanedTopic, sessions: localSessions)
                    let name = app.bundleId == "com.openai.codex" || app.name.isEmpty ? vendor.rawValue : app.name

                    let elapsedSec = Self.parseElapsedSeconds(stats?.etime ?? "-")
                    let procID = "\(app.pid)-desktop"
                    var process = AgentProcess(
                        id: procID,
                        pid: app.pid,
                        name: name,
                        vendor: vendor,
                        sourceKind: .desktopApp,
                        sourceBadge: isPWA ? "웹 앱 (PWA)" : "데스크탑 앱",
                        activityState: .unknown,
                        cpuPercent: cpu,
                        memoryMB: stats?.memMB ?? 0,
                        elapsedTime: stats?.etime ?? "-",
                        commandLine: app.bundlePath ?? app.name,
                        bundleIdentifier: app.bundleId,
                        workingDirectory: nil,
                        browserName: nil,
                        tabURL: nil,
                        chatTopic: cleanedTopic,
                        desktopWindowTitle: rawTarget,
                        linkedSession: chatMatch?.session,
                        isLinkedToLiveSession: chatMatch?.isExact == true,
                        chatTurn: chatMatch?.session.turn ?? ChatTurnPreview(),
                        recentChatTitle: chatMatch.flatMap { $0.isExact ? nil : $0.session.title },
                        recentChatFromDesktop: chatMatch?.session.isDesktopRecording == true,
                        projectName: nil,
                        gitBranch: nil,
                        elapsedSeconds: elapsedSec,
                        lastActiveAt: .distantPast
                    )
                    if let match = chatMatch, match.isExact {
                        process = SessionActivityResolver.apply(match.session, to: process)
                    }
                    if let state = DesktopWorkActivity.read(pid: app.pid, vendor: vendor, expectedTitle: rawTarget) {
                        let key = process.activitySessionKey ?? "\(vendor.rawValue):window:\(app.pid):\(rawTarget ?? "")"
                        let before = previousProcesses[procID]
                        let unchanged = before?.activitySessionKey == key && before?.activityState == state
                        let date = unchanged ? (before?.sessionActivity.updatedAt ?? Date()) : Date()
                        process.activityState = state
                        process.sessionActivity = SessionActivity(state: state, updatedAt: date, startedAt: before?.sessionActivity.startedAt ?? date)
                        process.activitySessionKey = key
                        process.lastActiveAt = date
                    }
                    detected.append(process)
                    seenPIDs.insert(app.pid)
                    desktopPIDByVendor[vendor, default: []].insert(app.pid)
                }
            }

            // 2. Real CLI AI Processes (중복 자식 프로세스·래퍼·헬퍼 필터링 및 부모-자식 병합)
            var matchedCLIEntries: [(entry: PSEntry, vendor: AgentVendor)] = []
            for entry in psMap.values where entry.pid != myPID && !seenPIDs.contains(entry.pid) {
                let lowerArgs = entry.args.lowercased()
                let lowerComm = entry.comm.lowercased()
                if Self.shouldIgnoreProcess(comm: lowerComm, args: lowerArgs) { continue }
                if let vendor = Self.matchCLIVendor(comm: lowerComm, args: lowerArgs) {
                    // 이미 감지된 데스크탑 앱의 내부 자식 프로세스(예: Codex.app의 app-server/helper)면 제외
                    if let dPIDs = desktopPIDByVendor[vendor], Self.hasAncestor(pid: entry.pid, in: dPIDs, psMap: psMap) {
                        continue
                    }
                    matchedCLIEntries.append((entry, vendor))
                }
            }

            // 같은 벤더의 CLI 부모-자식 체인 중복 제거 (예: node -> codex-darwin-arm64 중복 노출 방지)
            var cliPIDsByVendor: [AgentVendor: Set<Int32>] = [:]
            for item in matchedCLIEntries {
                cliPIDsByVendor[item.vendor, default: []].insert(item.entry.pid)
            }

            for (entry, vendor) in matchedCLIEntries {
                if let sameVendorPIDs = cliPIDsByVendor[vendor],
                   Self.hasAncestor(pid: entry.pid, in: sameVendorPIDs, psMap: psMap) {
                    continue
                }
                let cwd = Self.resolveCWD(pid: entry.pid)
                // 작업 디렉토리가 루트(`/`)인 백그라운드 데몬/헬퍼 프로세스는 제외
                if cwd == "/" { continue }
                let projName = cwd.map { ($0 as NSString).lastPathComponent }
                let gitBranch = cwd.flatMap { AgentOrchestrator.gitStatus(at: $0)?.branch }
                let badge = cwd.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "PID \(entry.pid)"

                let elapsedSec = Self.parseElapsedSeconds(entry.etime)
                let procID = "\(entry.pid)-cli"
                let estimatedStart = elapsedSec < Int.max ? Date().addingTimeInterval(-TimeInterval(elapsedSec)) : Date()
                let chatMatch = ChatActivityLink.cli(
                    vendor: vendor, commandLine: entry.args, directory: cwd,
                    startedAt: elapsedSec < Int.max ? estimatedStart : nil, sessions: localSessions,
                    openFiles: Self.openSessionFiles(pid: entry.pid)
                )

                var proc = AgentProcess(
                    id: procID,
                    pid: entry.pid,
                    name: Self.cleanCLIName(vendor: vendor, comm: entry.comm),
                    vendor: vendor,
                    sourceKind: .cli,
                    sourceBadge: badge,
                    activityState: .unknown,
                    cpuPercent: entry.cpu,
                    memoryMB: entry.memMB,
                    elapsedTime: entry.etime,
                    commandLine: entry.args,
                    bundleIdentifier: nil,
                    workingDirectory: cwd,
                    browserName: nil,
                    tabURL: nil,
                    chatTopic: chatMatch.flatMap { $0.isExact ? $0.session.title : nil },
                    terminalTTY: ChatNavigation.ttyPath(entry.tty),
                    linkedSession: chatMatch?.session,
                    isLinkedToLiveSession: chatMatch?.isExact == true,
                    chatTurn: chatMatch?.session.turn ?? ChatTurnPreview(),
                    recentChatTitle: chatMatch.flatMap { $0.isExact ? nil : $0.session.title },
                    projectName: projName,
                    gitBranch: gitBranch,
                    elapsedSeconds: elapsedSec,
                    lastActiveAt: .distantPast
                )
                if let match = chatMatch, match.isExact {
                    proc = SessionActivityResolver.apply(match.session, to: proc)
                }
                detected.append(proc)
            }

            let appNames = Set(snapshots.map { $0.name.lowercased() }.filter { !$0.isEmpty })
            let bundleIDs = Set(snapshots.compactMap { $0.bundleId?.lowercased() })
            var seenPaths = Set<String>()
            var quickList: [(String, String, String)] = []
            for s in snapshots {
                guard !s.name.isEmpty, s.bundleId != "com.msyu.AgentDock",
                      let bp = s.bundlePath, bp.hasSuffix(".app"), !seenPaths.contains(bp) else { continue }
                seenPaths.insert(bp)
                quickList.append((s.name, s.bundleId ?? s.name, bp))
            }
            quickList.sort { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }

            Task { @MainActor [weak self] in
                guard let self else { return }
                // Diff-before-Publish: 변경이 있을 때만 @Published 갱신해 불필요한 SwiftUI 리렌더링 방지
                self.desktopAndCLI = detected
                if self.detectedLocalSessions != localSessions {
                    self.detectedLocalSessions = localSessions
                    let replies = self.widgetReplyObserver.completedDesktopReplies(in: localSessions)
                    self.noticeWidgetReplies(replies)
                }
                self.publishProcesses()
                if self.runningAppNamesLowercased != appNames {
                    self.runningAppNamesLowercased = appNames
                }
                if self.runningAppBundleIDsLowercased != bundleIDs {
                    self.runningAppBundleIDsLowercased = bundleIDs
                }
                let quickChanged = self.runningMacAppsSnapshot.count != quickList.count
                    || zip(self.runningMacAppsSnapshot, quickList).contains { $0.path != $1.2 || $0.name != $1.0 }
                if quickChanged {
                    self.runningMacAppsSnapshot = quickList
                }
                self.lastUpdated = Date()
                self.isScanning = false
            }
        }
    }

    func refreshBrowserTabs() {
        guard scanBrowserTabs else {
            webTabs = []
            browserAutomationHint = nil
            publishProcesses()
            return
        }
        guard !scanningBrowsers else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        scanningBrowsers = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let snapshot = BrowserTabs.scan(runningBundleIDs: running)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scanningBrowsers = false
                guard self.scanBrowserTabs else { return }
                let previous = Dictionary(uniqueKeysWithValues: self.webTabs.map { ($0.id, $0) })
                // Prefer the selected copy of an identical conversation in the same browser.
                let ordered = snapshot.tabs.sorted {
                    ($0.browserTarget?.isSelected == true ? 1 : 0) > ($1.browserTarget?.isSelected == true ? 1 : 0)
                }
                var seen = Set<String>()
                self.webTabs = ordered.compactMap { tab in
                    guard let target = tab.browserTarget,
                          seen.insert("\(target.browserID)|\(target.url)").inserted else { return nil }
                    var copy = tab
                    if let before = previous[tab.id],
                       !target.isSelected || before.browserTarget?.isSelected == true,
                       before.tabURL == tab.tabURL {
                        copy.lastActiveAt = before.lastActiveAt
                    }
                    return copy
                }
                self.browserAutomationHint = snapshot.unavailable.isEmpty ? nil
                    : snapshot.unavailable.joined(separator: " · ")
                self.publishProcesses()
            }
        }
    }

    private func refreshGeminiPreview() {
        guard !scanningGemini else { return }
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: GeminiDesktopChat.bundleID).first?.processIdentifier else {
            geminiPreview = nil
            geminiPreviewHint = nil
            geminiAppQuota = nil
            geminiQuotaPID = nil
            widgetReplyObserver.resetGemini()
            publishProcesses()
            return
        }
        if geminiQuotaPID != pid {
            geminiAppQuota = nil
            geminiQuotaPID = pid
        }
        scanningGemini = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let quota = GeminiAppUsage.read(pid: pid)
            let title = GeminiDesktopChat.frontChatTitle(pid: pid)
            let result = Result { try GeminiDesktopChat.read(pid: pid) }
            let currentTitle = GeminiDesktopChat.frontChatTitle(pid: pid)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scanningGemini = false
                if let quota {
                    if self.geminiAppQuota != quota { self.geminiAppQuota = quota }
                } else if let previous = self.geminiAppQuota, !previous.isStale {
                    self.geminiAppQuota?.isStale = true
                }
                switch result {
                case .success(let snapshot):
                    if let title, title == currentTitle {
                        let turn = ChatTurnPreview.lastTurn(in: snapshot.messages)
                        let state = snapshot.activityState
                        let before = self.geminiPreview
                        let questionID = snapshot.messages.last(where: \.isUser)?.id
                        let sameTurn = before?.pid == pid && before?.title == title
                            && before?.questionID == questionID && before?.turn.question == turn.question
                        let unchanged = sameTurn && before?.activity.state == state
                        let date = unchanged ? (before?.activity.updatedAt ?? Date()) : Date()
                        let activity = SessionActivity(state: state, updatedAt: date,
                            startedAt: sameTurn ? before?.activity.startedAt : (state == .working ? date : nil))
                        self.geminiPreview = (pid, title, turn, activity, questionID)
                    } else {
                        self.geminiPreview = nil
                    }
                    self.geminiPreviewHint = nil
                    if let title, title == currentTitle,
                       self.widgetReplyObserver.geminiReplyCompleted(snapshot, pid: pid, title: title) {
                        self.noticeWidgetReplies([.gemini])
                    }
                case .failure(let error):
                    self.geminiPreview = nil
                    self.geminiPreviewHint = error.localizedDescription
                }
                self.publishProcesses()
            }
        }
    }

    func acknowledgeWidgetReply(_ vendor: AgentVendor) {
        if pendingWidgetReplies.contains(vendor) { pendingWidgetReplies.remove(vendor) }
    }

    private func noticeWidgetReplies(_ vendors: Set<AgentVendor>) {
        guard !vendors.isEmpty else { return }
        let updated = pendingWidgetReplies.union(vendors)
        if updated != pendingWidgetReplies { pendingWidgetReplies = updated }
    }

    private func publishProcesses() {
        var combined = desktopAndCLI + webTabs + orcaStore.processes
        if let preview = geminiPreview, let index = combined.firstIndex(where: {
            $0.sourceKind == .desktopApp && $0.pid == preview.pid
                && $0.bundleIdentifier == GeminiDesktopChat.bundleID
                && $0.desktopWindowTitle == preview.title
        }) {
            combined[index].chatTurn = preview.turn
            combined[index].recentChatTitle = nil
            combined[index].linkedSession = nil
            combined[index].isLinkedToLiveSession = false
            combined[index].activityState = preview.activity.state
            combined[index].sessionActivity = preview.activity
            combined[index].activitySessionKey = "Gemini:window:\(preview.pid):\(preview.title)"
            combined[index].lastActiveAt = preview.activity.updatedAt ?? .distantPast
        }
        combined.sort {
            if $0.lastActiveAt != $1.lastActiveAt { return $0.lastActiveAt > $1.lastActiveAt }
            if $0.elapsedSeconds != $1.elapsedSeconds { return $0.elapsedSeconds < $1.elapsedSeconds }
            return $0.id < $1.id
        }
        if combined != agentProcesses { agentProcesses = combined }
        observeCompanion()
    }

    func isAppRunning(_ app: ManagedApp) -> Bool {
        let lt = app.target.lowercased()
        let ln = app.name.lowercased()
        if app.launchKind == .macApp {
            if runningAppNamesLowercased.contains(ln) || runningAppNamesLowercased.contains(lt) || runningAppBundleIDsLowercased.contains(lt) { return true }
            return app.processKeywords.contains { kw in
                let l = kw.lowercased()
                return runningAppNamesLowercased.contains { $0.contains(l) } || runningAppBundleIDsLowercased.contains { $0.contains(l) }
            }
        }
        if app.launchKind == .cliCommand {
            return agentProcesses.contains { p in
                p.sourceKind == .cli && app.processKeywords.contains { p.commandLine.lowercased().contains($0.lowercased()) || p.vendor.rawValue.lowercased() == $0.lowercased() }
            }
        }
        if app.launchKind == .webApp {
            if runningAppNamesLowercased.contains(ln) || runningAppNamesLowercased.contains("google \(ln)") {
                return true
            }
            let hasMatchingApp = app.processKeywords.contains { kw in
                let l = kw.lowercased()
                return runningAppNamesLowercased.contains { $0.contains(l) }
                    || runningAppBundleIDsLowercased.contains { $0.contains(l) }
            }
            if hasMatchingApp { return true }
            return agentProcesses.contains { p in
                if p.sourceKind == .desktopApp && (p.vendor.rawValue.lowercased() == ln || p.name.lowercased().contains(ln)) {
                    return true
                }
                if p.sourceKind == .browserTab {
                    return app.processKeywords.contains {
                        (p.tabURL ?? "").lowercased().contains($0.lowercased())
                            || p.name.lowercased().contains($0.lowercased())
                    }
                }
                return false
            }
        }
        return false
    }

    /// 실행 중 여부 -> 최근 실행·활동 시각 -> 사용 빈도 -> 단축키/이름 순으로 앱 목록 우선순위 정렬
    func sortAppsByPriority(_ apps: [ManagedApp]) -> [ManagedApp] {
        apps.sorted { lhs, rhs in
            let lRun = isAppRunning(lhs)
            let rRun = isAppRunning(rhs)
            if lRun != rRun { return lRun }

            let lActive = latestActivityDate(for: lhs)
            let rActive = latestActivityDate(for: rhs)
            if abs(lActive.timeIntervalSince(rActive)) > 1.0 {
                return lActive > rActive
            }

            if lhs.launchCount != rhs.launchCount {
                return lhs.launchCount > rhs.launchCount
            }

            let lSlot = lhs.shortcutIndex ?? Int.max
            let rSlot = rhs.shortcutIndex ?? Int.max
            if lSlot != rSlot { return lSlot < rSlot }

            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func latestActivityDate(for app: ManagedApp) -> Date {
        let launched = app.lastLaunchedAt ?? .distantPast
        let ln = app.name.lowercased()
        let lt = app.target.lowercased()
        let procLatest = agentProcesses
            .filter { proc in
                if app.launchKind == .cliCommand {
                    guard proc.sourceKind == .cli else { return false }
                    return app.processKeywords.contains {
                        proc.commandLine.lowercased().contains($0.lowercased())
                            || proc.vendor.rawValue.lowercased() == $0.lowercased()
                    }
                }
                if proc.name.lowercased() == ln || proc.vendor.rawValue.lowercased() == ln { return true }
                if let bid = proc.bundleIdentifier?.lowercased(), bid == lt { return true }
                return app.processKeywords.contains { kw in
                    let l = kw.lowercased()
                    return proc.name.lowercased().contains(l)
                        || (proc.tabURL ?? "").lowercased().contains(l)
                }
            }
            .map(\.lastActiveAt)
            .max() ?? .distantPast
        return max(launched, procLatest)
    }

    func focusProcess(_ process: AgentProcess) {
        navigationError = nil
        if let tab = process.browserTarget {
            navigate {
                let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
                guard running.contains(tab.browserID.lowercased()) else {
                    throw ChatNavigationFailure("선택한 브라우저가 종료되었습니다.")
                }
                try BrowserTabs.focus(tab)
            }
        } else if process.sourceKind == .desktopApp {
            guard let app = NSRunningApplication(processIdentifier: process.pid),
                  app.bundleIdentifier == process.bundleIdentifier else {
                navigationError = "대화 앱이 종료되었습니다. 목록을 새로고침해 주세요."
                return
            }
            if process.vendor == .orca {
                app.unhide()
                app.activate()
                return
            }
            if process.isLinkedToLiveSession, let session = process.linkedSession,
               session.vendor == .codex || (session.vendor == .claude && session.isDesktopRecording) {
                openRecording(session)
                return
            }
            app.unhide()
            app.activate()
            navigate { try ChatNavigation.focusDesktopWindow(pid: process.pid, title: process.desktopWindowTitle) }
        } else {
            navigate {
                let current = Self.runCommand("/bin/ps", ["-o", "tty=", "-p", "\(process.pid)"])
                guard let tty = process.terminalTTY, ChatNavigation.ttyPath(current.stdout.first) == tty,
                      let host = Self.findHostTerminalOrIDE(forPID: process.pid),
                      let bundleID = host.bundleIdentifier else {
                    throw ChatNavigationFailure("실행 중인 세션의 터미널 탭을 확인할 수 없습니다.")
                }
                try ChatNavigation.focusTerminal(bundleID: bundleID, tty: tty)
            }
        }
    }

    func openRecording(_ session: DetectedLocalSession) {
        navigationError = nil
        if session.isOrcaRecording {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.stablyai.orca").first,
                  !app.isTerminated else {
                navigationError = "Orca가 종료되었습니다. 목록을 새로고침해 주세요."
                return
            }
            app.unhide()
            app.activate()
            return
        }
        switch session.vendor {
        case .codex:
            openCodexThread(session)
        case .claude where session.isDesktopRecording:
            let id = session.sessionId
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let link = Result { try ClaudeDesktopSessions.link(for: id) }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch link {
                    case .success(let url): self.openDesktopLink(url, bundleID: ClaudeDesktopSessions.bundleID)
                    case .failure(let error): self.navigationError = error.localizedDescription
                    }
                }
            }
        case .claude, .gemini:
            if session.canResumeCLI {
                AgentOrchestrator.resumeLocalSession(session)
            } else {
                navigationError = "이 기록의 세션 ID나 작업 폴더를 확인할 수 없습니다."
            }
        default:
            navigationError = "이 종류의 대화는 직접 이동할 수 없습니다."
        }
    }

    private func openCodexThread(_ session: DetectedLocalSession) {
        guard let url = ChatNavigation.codexURL(sessionID: session.sessionId) else {
            navigationError = "정확한 Codex 스레드 ID를 확인할 수 없습니다."
            return
        }
        openDesktopLink(url, bundleID: "com.openai.codex")
    }

    private func openDesktopLink(_ url: URL, bundleID: String) {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: bundleID) else {
            navigationError = "이 대화 링크를 열 데스크톱 앱을 찾지 못했습니다."
            return
        }
        workspace.open([url], withApplicationAt: app, configuration: .init()) { [weak self] _, error in
            if let error {
                Task { @MainActor [weak self] in self?.navigationError = error.localizedDescription }
            }
        }
    }

    private func navigate(_ action: @escaping @Sendable () throws -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try action()
            } catch {
                Task { @MainActor [weak self] in self?.navigationError = error.localizedDescription }
            }
        }
    }

    func terminateProcess(_ process: AgentProcess) {
        guard process.vendor != .orca else { return }
        guard process.sourceKind != .browserTab, process.pid > 1,
              process.pid != ProcessInfo.processInfo.processIdentifier else { return }
        if let app = NSRunningApplication(processIdentifier: process.pid) {
            app.terminate()
        } else {
            kill(process.pid, SIGTERM)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.refresh(force: true) }
    }

    // MARK: - Private Real System Scanners

    private struct PSEntry { let pid: Int32; let ppid: Int32; let cpu: Double; let memMB: Double; let etime: String; let tty: String; let comm: String; let args: String }

    nonisolated private static func shouldIgnoreProcess(comm: String, args: String) -> Bool {
        let ignoredComms: Set<String> = ["ps", "grep", "osascript", "zsh", "bash", "sh", "fish", "env", "caffeinate", "login", "sudo", "rg", "ripgrep", "esbuild", "watchman"]
        if ignoredComms.contains(comm) { return true }
        let ignoredSubstrings = [
            "agentdock", "--type=renderer", "--type=gpu-process", "--type=utility",
            "helper (", "app-server", "mcp-server", "/mcp", "--mcp",
            "language-server", "crashpad", "shipit", "squirrel", "updater", "node-gyp",
            ".app/contents/"
        ]
        return ignoredSubstrings.contains { args.contains($0) }
    }

    nonisolated private static func hasAncestor(pid: Int32, in targetPIDs: Set<Int32>, psMap: [Int32: PSEntry]) -> Bool {
        var cur = psMap[pid]?.ppid ?? 0
        for _ in 0..<8 {
            guard cur > 1 else { return false }
            if targetPIDs.contains(cur) { return true }
            cur = psMap[cur]?.ppid ?? 0
        }
        return false
    }

    nonisolated private static func runCommand(_ path: String, _ args: [String]) -> (stdout: [String], stderr: String, status: Int32) {
        do {
            let result = try SystemCommand.run(path, args, timeout: 5)
            return (result.stdout.components(separatedBy: .newlines), result.stderr, result.status)
        } catch {
            return ([], error.localizedDescription, -1)
        }
    }

    /// ChatGPT Computer Use, ChatGPT Dot, Dock Extra 등 백그라운드 보조 프로세스 제외
    nonisolated private static func isIgnoredDesktopHelper(name: String, path: String) -> Bool {
        let ignoredKeywords = [
            "dock extra", "computer use", "chatgpt dot", "helper",
            "launcher", "updater", "menubar", "menu bar", "crashpad", "shipit"
        ]
        if ignoredKeywords.contains(where: { name.contains($0) }) { return true }
        if path.contains(".app/contents/") { return true }
        return false
    }

    /// 모든 Space를 포함해 실제 크기(120x80 이상) 창이 열려 있는 PID 집합 반환
    nonisolated private static func collectVisibleWindowPIDs() -> Set<Int32> {
        var result = Set<Int32>()
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return result
        }
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? NSNumber else { continue }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }
            if let bounds = info[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double,
               w >= 120, h >= 80 {
                result.insert(ownerPID.int32Value)
            }
        }
        return result
    }

    nonisolated private static func collectWindowTitlesByPID() -> [Int32: String] {
        var largest: [Int32: (area: Double, title: String)] = [:]
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        for info in list {
            guard let pidNum = info[kCGWindowOwnerPID as String] as? NSNumber else { continue }
            let pid = pidNum.int32Value
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }
            guard let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double,
                  width >= 120, height >= 80,
                  let title = info[kCGWindowName as String] as? String else { continue }
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let area = width * height
            if area > (largest[pid]?.area ?? 0) { largest[pid] = (area, trimmed) }
        }
        return largest.mapValues { $0.title }
    }

    /// 화면 기록 권한 없이도 AI 데스크탑 앱의 현재 창 제목을 가져오는 15초 캐시 배치 AppleScript
    nonisolated private static func fetchFrontWindowTitlesCached(appNames: [String], force: Bool) -> [String: String] {
        guard !appNames.isEmpty else { return [:] }
        let now = Date()
        MonitorCache.lock.lock()
        if !force, let cached = MonitorCache.axWindowTitles, now.timeIntervalSince(cached.timestamp) < 15.0 {
            MonitorCache.lock.unlock()
            return cached.titles
        }
        MonitorCache.lock.unlock()

        let uniqueNames = Array(Set(appNames))
        let nameList = uniqueNames.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ", ")
        let script = """
        set out to ""
        tell application "System Events"
            repeat with appName in {\(nameList)}
                if exists process appName then
                    try
                        tell process appName
                            if (count of windows) > 0 then
                                set t to name of window 1
                                if t is not missing value and t is not "" then
                                    set out to out & appName & "|||" & t & linefeed
                                end if
                            end if
                        end tell
                    end try
                end if
            end repeat
        end tell
        return out
        """
        let res = runCommand("/usr/bin/osascript", ["-e", script])
        var map: [String: String] = [:]
        for line in res.stdout where line.contains("|||") {
            let parts = line.components(separatedBy: "|||")
            if parts.count >= 2 {
                let app = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !app.isEmpty && !title.isEmpty { map[app] = title }
            }
        }
        MonitorCache.lock.lock()
        MonitorCache.axWindowTitles = (map, now)
        MonitorCache.lock.unlock()
        return map
    }

    /// 브라우저 탭/앱 창 제목에서 앞/뒤의 불필요한 서비스 이름 접두·접미사를 제거해 실제 대화 주제만 남김
    nonisolated private static func cleanChatTitle(_ raw: String?, vendor: AgentVendor) -> String? {
        guard var title = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        let brands = ["Google Gemini", "Gemini", "Google AI Studio", "Claude Code", "Claude", "ChatGPT", "Codex", "Perplexity", vendor.rawValue]
        for brand in brands {
            for separator in [" - ", " – ", " — ", " | "] {
                let prefix = brand + separator
                let suffix = separator + brand
                if title.lowercased().hasPrefix(prefix.lowercased()) {
                    title = String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if title.lowercased().hasSuffix(suffix.lowercased()) {
                    title = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        let genericNames = Set((brands + ["new chat", "새 채팅", "새 대화", "untitled", "home", "홈",
                                          "computer use", "computer use controls", "chatgpt dot"]).map { $0.lowercased() })
        guard !title.isEmpty, !genericNames.contains(title.lowercased()) else { return nil }
        return title
    }

    nonisolated private static func openSessionFiles(pid: Int32) -> Set<String> {
        guard let result = try? SystemCommand.run("/usr/sbin/lsof", ["-a", "-p", String(pid), "-Fn"], timeout: 0.8), result.status == 0 else { return [] }
        return Set(result.stdout.split(separator: "\n").compactMap { line in
            guard line.first == "n" else { return nil }
            let path = String(line.dropFirst())
            return path.hasSuffix(".jsonl") || path.hasSuffix(".json") ? path : nil
        })
    }

    nonisolated private static func resolveCWD(pid: Int32) -> String? {
        let lines = runCommand("/usr/sbin/lsof", ["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"]).stdout
        for line in lines where line.hasPrefix("n/") {
            return String(line.dropFirst())
        }
        return nil
    }

    nonisolated private static func decodeProjectName(from parentDir: String, vendor: AgentVendor) -> String {
        if vendor == .claude && parentDir.hasPrefix("-") {
            let parts = parentDir.split(separator: "-").map(String.init)
            if let last = parts.last, !last.isEmpty { return last }
        }
        if parentDir == "chats" || parentDir == "sessions" {
            return vendor.rawValue
        }
        return parentDir
    }

    nonisolated private static func cachedLogPreview(for file: URL, vendor: AgentVendor, modifiedAt: Date) -> ChatLogPreview {
        MonitorCache.lock.lock()
        let cached = MonitorCache.logPreviews[file.path]
        MonitorCache.lock.unlock()
        if let cached, cached.mtime == modifiedAt { return cached.preview }

        let preview = ChatLogPreview.read(file, vendor: vendor)
        MonitorCache.lock.lock()
        if MonitorCache.logPreviews.count >= 512 { MonitorCache.logPreviews.removeAll() }
        MonitorCache.logPreviews[file.path] = (modifiedAt, preview)
        MonitorCache.lock.unlock()
        return preview
    }

    nonisolated private static func scanLocalCLISessionsCached(force: Bool) -> [DetectedLocalSession] {
        let now = Date()
        MonitorCache.lock.lock()
        if !force, let cached = MonitorCache.localSessions, now.timeIntervalSince(cached.timestamp) < 1.5 {
            MonitorCache.lock.unlock()
            return cached.items
        }
        MonitorCache.lock.unlock()

        let items = scanLocalCLISessions()
        MonitorCache.lock.lock()
        MonitorCache.localSessions = (items, now)
        MonitorCache.lock.unlock()
        return items
    }

    nonisolated private static func scanLocalCLISessions() -> [DetectedLocalSession] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let cutoff = Date().addingTimeInterval(-7 * 86400) // last 7 days
        var found: [DetectedLocalSession] = []
        let codeHome = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? "\(home)/.codex"
        let codexTitles = ChatLogPreview.codexTitles(at: URL(filePath: codeHome).appendingPathComponent("session_index.jsonl"))

        let roots: [(AgentVendor, String, Set<String>)] = [
            (.claude, "\(home)/.claude/projects", ["jsonl"]),
            (.codex, "\(codeHome)/sessions", ["jsonl"]),
            (.gemini, GeminiSessionReader.storageRoot().appendingPathComponent("tmp").path, ["json", "jsonl"])
        ]

        for (vendor, rootPath, exts) in roots {
            guard fm.fileExists(atPath: rootPath) else { continue }
            let url = URL(fileURLWithPath: rootPath)
            guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
            var candidates: [(URL, Date)] = []
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                guard exts.contains(ext) else { continue }
                if vendor == .claude, fileURL.pathComponents.contains("subagents") { continue }
                if vendor == .gemini {
                    let fname = fileURL.lastPathComponent.lowercased()
                    let parentName = fileURL.deletingLastPathComponent().lastPathComponent.lowercased()
                    // Gemini CLI 실제 채팅 파일(chats/session-*.{json,jsonl})만 수집하고 logs.json/tools.json/checkpoint 제외
                    guard fname.hasPrefix("session-"), parentName == "chats" else { continue }
                }
                guard let vals = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      vals.isRegularFile == true,
                      let mod = vals.contentModificationDate,
                      mod >= cutoff else { continue }
                candidates.append((fileURL, mod))
            }
            candidates.sort { $0.1 > $1.1 }
            var count = 0
            var geminiSessionIDs = Set<String>()
            for (fileURL, mod) in candidates {
                guard count < 15 else { break }
                let rawParent = fileURL.deletingLastPathComponent().lastPathComponent
                var projectName = decodeProjectName(from: rawParent, vendor: vendor)
                var sessionPath = fileURL.deletingLastPathComponent().path
                let summary: String?
                let resolvedSessionId: String?
                let turn: ChatTurnPreview
                var isDesktopRecording = false
                var isOrcaRecording = false
                var latestReplyCompletedAt: Date?
                var activity = SessionActivity()

                if vendor == .gemini {
                    guard let conversation = geminiPreview(for: fileURL, modifiedAt: mod),
                          !conversation.isSubagent, !conversation.messages.isEmpty else { continue }
                    if let id = conversation.sessionID, !geminiSessionIDs.insert(id).inserted { continue }
                    resolvedSessionId = conversation.sessionID
                    summary = conversation.previewTitle
                    turn = ChatTurnPreview.lastTurn(in: conversation.messages)
                    if let directory = GeminiSessionReader.workDirectory(for: fileURL) {
                        sessionPath = directory
                        projectName = URL(filePath: directory).lastPathComponent
                    }
                } else {
                    let preview = cachedLogPreview(for: fileURL, vendor: vendor, modifiedAt: mod)
                    guard !preview.isSubagent else { continue }
                    isDesktopRecording = preview.isDesktopRecording
                    isOrcaRecording = preview.isOrcaRecording
                    latestReplyCompletedAt = preview.latestReplyCompletedAt
                    activity = preview.activity
                    let stem = fileURL.deletingPathExtension().lastPathComponent
                    let fallbackID = stem.range(of: #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"#, options: .regularExpression).map { String(stem[$0]) }
                    resolvedSessionId = preview.sessionID ?? fallbackID
                    let indexedTitle = vendor == .codex ? resolvedSessionId.flatMap { codexTitles[$0.lowercased()] } : nil
                    summary = indexedTitle ?? preview.title ?? ChatTurnPreview.snippet(preview.firstQuestion ?? preview.turn.question, limit: 100)
                    turn = preview.turn
                    guard summary != nil || !turn.isEmpty else { continue }
                    if let directory = preview.directory, directory.hasPrefix("/") {
                        sessionPath = directory
                        projectName = URL(filePath: directory).lastPathComponent
                    } else if vendor == .codex, Int(projectName) != nil {
                        projectName = "Codex"
                    }
                }

                let fallbackTitle = "\(projectName) 세션"
                found.append(DetectedLocalSession(
                    id: fileURL.path,
                    vendor: vendor,
                    title: summary ?? fallbackTitle,
                    projectName: projectName,
                    lastPrompt: turn.question,
                    path: sessionPath,
                    modifiedAt: mod,
                    sessionId: resolvedSessionId,
                    turn: turn,
                    isDesktopRecording: isDesktopRecording,
                    isOrcaRecording: isOrcaRecording,
                    latestReplyCompletedAt: latestReplyCompletedAt,
                    activity: activity
                ))
                count += 1
            }
        }
        return ChatNavigation.recordings(found, representedBy: [])
    }

    nonisolated private static func geminiPreview(for file: URL, modifiedAt: Date) -> GeminiConversation? {
        MonitorCache.lock.lock()
        let cached = MonitorCache.geminiPreviews[file.path]
        MonitorCache.lock.unlock()
        if let cached, cached.mtime == modifiedAt { return cached.conversation }

        guard let full = try? GeminiSessionReader.read(file) else { return nil }
        var preview = full
        let latest = ChatTurnPreview.lastTurn(in: full.messages)
        preview.messages = [
            latest.question.map { GeminiMessage(id: "question", isUser: true, text: $0) },
            latest.answer.map { GeminiMessage(id: "answer", isUser: false, text: $0) }
        ].compactMap { $0 }
        MonitorCache.lock.lock()
        if MonitorCache.geminiPreviews.count >= 128 { MonitorCache.geminiPreviews.removeAll() }
        MonitorCache.geminiPreviews[file.path] = (modifiedAt, preview)
        MonitorCache.lock.unlock()
        return preview
    }

    nonisolated static func browserVendor(for address: String) -> AgentVendor? {
        BrowserTabs.browserVendor(for: address)
    }

    nonisolated private static func findHostTerminalOrIDE(forPID startPID: Int32) -> NSRunningApplication? {
        guard startPID > 0 else { return nil }
        var currentPID = startPID
        for _ in 0..<10 {
            let res = runCommand("/bin/ps", ["-o", "ppid=", "-p", "\(currentPID)"])
            guard let ppidStr = res.stdout.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let ppid = Int32(ppidStr), ppid > 1 else { break }
            if let app = NSRunningApplication(processIdentifier: ppid),
               app.activationPolicy == .regular {
                return app
            }
            currentPID = ppid
        }
        return nil
    }

    nonisolated private static func parseElapsedSeconds(_ etime: String) -> Int {
        let trimmed = etime.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-", trimmed != "웹" else { return Int.max }
        var days = 0
        var timePart = trimmed
        if let dashIdx = trimmed.firstIndex(of: "-") {
            days = Int(trimmed[..<dashIdx]) ?? 0
            timePart = String(trimmed[trimmed.index(after: dashIdx)...])
        }
        let comps = timePart.split(separator: ":").compactMap { Int($0) }
        switch comps.count {
        case 3: return days * 86400 + comps[0] * 3600 + comps[1] * 60 + comps[2]
        case 2: return days * 86400 + comps[0] * 60 + comps[1]
        case 1: return days * 86400 + comps[0]
        default: return Int.max
        }
    }

    /// 이미 열려 있는 브라우저 탭 중 URL 키워드(예: gemini.google.com)와 일치하는 탭으로 포커스 이동
    nonisolated private static func parsePS(lines: [String]) -> [Int32: PSEntry] {
        var result: [Int32: PSEntry] = [:]
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 7, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count >= 8,
                  let pid = Int32(parts[0]),
                  let ppid = Int32(parts[1]),
                  let cpu = Double(parts[2]),
                  let rss = Double(parts[3]) else { continue }
            result[pid] = PSEntry(
                pid: pid,
                ppid: ppid,
                cpu: cpu,
                memMB: rss / 1024.0,
                etime: String(parts[4]),
                tty: String(parts[5]),
                comm: (String(parts[6]) as NSString).lastPathComponent,
                args: String(parts[7])
            )
        }
        return result
    }

    nonisolated private static func matchDesktopVendor(_ text: String) -> AgentVendor? {
        if text.contains("com.stablyai.orca") { return .orca }
        if text.contains("gemini") || text.contains("aistudio") { return .gemini }
        if text.contains("claude") { return .claude }
        // 통합 ChatGPT.app(bundleId: com.openai.codex)이 .chatgpt보다 먼저 .codex로 분류되도록 순서 우선
        if text.contains("codex") { return .codex }
        if text.contains("chatgpt") { return .chatgpt }
        if text.contains("cursor") { return .cursor }
        if text.contains("windsurf") { return .windsurf }
        if text.contains("ollama") { return .ollama }
        return nil
    }

    nonisolated private static func matchCLIVendor(comm: String, args: String) -> AgentVendor? {
        let tokens = args.split(whereSeparator: { $0.isWhitespace }).prefix(4).map { (String($0) as NSString).lastPathComponent.lowercased() }
        if tokens.contains("claude") || comm.hasPrefix("claude") || args.contains("claude-code") || args.contains("@anthropic-ai/claude") { return .claude }
        if tokens.contains("codex") || comm.hasPrefix("codex") || args.contains("@openai/codex") || args.contains("/codex") { return .codex }
        if tokens.contains("gemini") || tokens.contains("agy") || comm == "agy" || args.contains("gemini-cli") || args.contains("antigravity-cli") || args.contains("@google/gemini") || args.contains("/gemini ") || args.hasSuffix("/gemini") { return .gemini }
        if tokens.contains("aider") { return .aider }
        if tokens.contains("ollama") && (args.contains("run") || args.contains("serve")) { return .ollama }
        return nil
    }

    nonisolated private static func cleanCLIName(vendor: AgentVendor, comm: String) -> String {
        switch vendor {
        case .claude: return "Claude Code CLI"
        case .codex: return "Codex CLI"
        case .gemini: return "Gemini CLI"
        case .aider: return "Aider CLI"
        case .ollama: return "Ollama CLI"
        default: return comm
        }
    }
}
