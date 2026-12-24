import Foundation
import SwiftUI

enum AppLaunchKind: String, Codable, CaseIterable, Identifiable {
    case macApp = "Mac 앱"
    case webApp = "웹 앱"
    case cliCommand = "CLI / 터미널"
    var id: String { rawValue }
    var iconName: String {
        switch self {
        case .macApp: return "app.dashed"
        case .webApp: return "globe"
        case .cliCommand: return "terminal"
        }
    }

    static func webURL(for target: String) -> URL? {
        let value = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains(where: \.isWhitespace),
              !value.hasPrefix("."), !value.hasPrefix("/"), !value.hasPrefix("~") else { return nil }
        let explicitScheme = value.contains("://")
        guard let url = URL(string: explicitScheme ? value : "https://\(value)"),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        if explicitScheme || host == "localhost" { return url }
        let parts = host.split(separator: ".")
        guard parts.count > 1, let last = parts.last else { return nil }
        let isIP = parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
        return last.allSatisfy(\.isLetter) || isIP ? url : nil
    }
}

enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case aiAgent = "AI 에이전트"
    case productivity = "생산성 / 유틸"
    case development = "개발"
    case communication = "커뮤니케이션"
    case other = "기타"
    var id: String { rawValue }
}

struct ManagedApp: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var subtitle: String
    var category: AppCategory
    var launchKind: AppLaunchKind
    var target: String
    var appPath: String?
    var processKeywords: [String]
    var symbolName: String
    var accentHex: String
    var isPinned: Bool = true
    var shortcutIndex: Int? = nil
    var launchCount: Int = 0
    var lastLaunchedAt: Date?

    var accentColor: Color { Color(hex: accentHex) ?? .accentColor }

    static let defaults: [ManagedApp] = [
        // 앱으로 이동 (데스크탑 · 웹 앱)
        ManagedApp(name: "Gemini", subtitle: "Google AI 웹 앱", category: .aiAgent, launchKind: .webApp, target: "https://gemini.google.com", appPath: nil, processKeywords: ["gemini.google.com", "gemini"], symbolName: "sparkles", accentHex: "4285F4", isPinned: true, shortcutIndex: 1),
        ManagedApp(name: "Claude", subtitle: "Anthropic 데스크탑 앱", category: .aiAgent, launchKind: .macApp, target: "Claude", appPath: "/Applications/Claude.app", processKeywords: ["claude"], symbolName: "brain.head.profile", accentHex: "D97757", isPinned: true, shortcutIndex: 2),
        ManagedApp(name: "Codex", subtitle: "OpenAI Codex 데스크탑 앱", category: .aiAgent, launchKind: .macApp, target: "Codex", appPath: "/Applications/Codex.app", processKeywords: ["codex"], symbolName: "curlybraces", accentHex: "5B6CFF", isPinned: true, shortcutIndex: 3),
        ManagedApp(name: "Aside", subtitle: "자주 쓰는 Mac 앱", category: .productivity, launchKind: .macApp, target: "Aside", appPath: "/Applications/Aside.app", processKeywords: ["aside"], symbolName: "sidebar.right", accentHex: "6366F1", isPinned: true, shortcutIndex: 4),
        ManagedApp(name: "Ego Lite", subtitle: "자주 쓰는 Mac 앱", category: .productivity, launchKind: .macApp, target: "Ego Lite", appPath: "/Applications/Ego Lite.app", processKeywords: ["ego lite", "egolite", "ego"], symbolName: "circle.hexagongrid.fill", accentHex: "EC4899", isPinned: true, shortcutIndex: 5),
        // CLI / 터미널로 이동
        ManagedApp(name: "Gemini CLI", subtitle: "터미널 Gemini 에이전트", category: .aiAgent, launchKind: .cliCommand, target: "gemini", appPath: nil, processKeywords: ["gemini"], symbolName: "terminal.fill", accentHex: "34A853", isPinned: true, shortcutIndex: 6),
        ManagedApp(name: "Claude Code CLI", subtitle: "터미널 Claude 코딩 에이전트", category: .aiAgent, launchKind: .cliCommand, target: "claude", appPath: nil, processKeywords: ["claude"], symbolName: "chevron.left.forwardslash.chevron.right", accentHex: "CC6B49", isPinned: true, shortcutIndex: 7),
        ManagedApp(name: "Codex CLI", subtitle: "터미널 OpenAI Codex CLI", category: .aiAgent, launchKind: .cliCommand, target: "codex", appPath: nil, processKeywords: ["codex"], symbolName: "curlybraces", accentHex: "5B6CFF", isPinned: true, shortcutIndex: 8)
    ]
}

enum AgentVendor: String, Codable, CaseIterable, Identifiable, Sendable {
    case gemini = "Gemini"
    case claude = "Claude"
    case codex = "Codex"
    case orca = "Orca"
    case chatgpt = "ChatGPT"
    case cursor = "Cursor"
    case windsurf = "Windsurf"
    case ollama = "Ollama"
    case aider = "Aider"
    case other = "AI 에이전트"
    var id: String { rawValue }

    var accentColor: Color {
        switch self {
        case .gemini: return Color(hex: "4285F4") ?? .blue
        case .claude: return Color(hex: "D97757") ?? .orange
        case .codex: return Color(hex: "5B6CFF") ?? .indigo
        case .orca: return Color(hex: "0EA5A4") ?? .teal
        case .chatgpt: return Color(hex: "10A37F") ?? .teal
        case .cursor: return Color(hex: "6366F1") ?? .indigo
        case .windsurf: return Color(hex: "06B6D4") ?? .cyan
        case .ollama: return Color(hex: "8B5CF6") ?? .purple
        case .aider: return Color(hex: "F59E0B") ?? .yellow
        case .other: return .secondary
        }
    }

    var symbolName: String {
        switch self {
        case .gemini: return "sparkles"
        case .claude: return "brain.head.profile"
        case .codex: return "curlybraces"
        case .orca: return "fish.fill"
        case .chatgpt: return "bubble.left.and.text.bubble.right.fill"
        case .cursor: return "cursorarrow.rays"
        case .windsurf: return "wind"
        case .ollama: return "server.rack"
        case .aider: return "wrench.and.screwdriver.fill"
        case .other: return "bolt.circle.fill"
        }
    }
}

enum ProcessSourceKind: String, Codable {
    case cli = "CLI 프로세스"
    case browserTab = "브라우저 탭"
    case desktopApp = "데스크탑 앱"
}

enum AgentActivityState: String, Codable, Sendable {
    case working = "작업 중"
    case waiting = "입력 대기"
    case idle = "대기 중"
    case completed = "답변 완료"
    case interrupted = "중단됨"
    case failed = "오류"
    case unknown = "상태 확인 불가"

    var isLiveWork: Bool { self == .working || self == .waiting }
    var isTerminal: Bool { self == .completed || self == .interrupted || self == .failed }

    var color: Color {
        switch self {
        case .working: return .green
        case .waiting: return .orange
        case .completed: return .green
        case .interrupted: return .yellow
        case .failed: return .red
        case .idle, .unknown: return .secondary
        }
    }
}

struct AgentProcess: Identifiable, Hashable {
    var id: String
    let pid: Int32
    let name: String
    let vendor: AgentVendor
    let sourceKind: ProcessSourceKind
    let sourceBadge: String
    var activityState: AgentActivityState
    let cpuPercent: Double
    let memoryMB: Double
    let elapsedTime: String
    let commandLine: String
    let bundleIdentifier: String?
    let workingDirectory: String?
    let browserName: String?
    let tabURL: String?
    var chatTopic: String? = nil
    var browserTarget: BrowserTabTarget? = nil
    var desktopWindowTitle: String? = nil
    var terminalTTY: String? = nil
    var linkedSession: DetectedLocalSession? = nil
    var isLinkedToLiveSession = false
    var chatTurn = ChatTurnPreview()
    var recentChatTitle: String? = nil
    var recentChatFromDesktop = false
    var projectName: String? = nil
    var gitBranch: String? = nil
    var elapsedSeconds: Int = Int.max
    var lastActiveAt: Date = Date()
    var sessionActivity = SessionActivity()
    var activitySessionKey: String? = nil

    var activityLabel: String {
        guard activityState == .unknown else { return activityState.rawValue }
        switch sourceKind {
        case .desktopApp: return "앱 실행 중"
        case .cli: return "프로세스 실행 중"
        case .browserTab: return "탭 열림"
        }
    }

    /// 사용자에게 가장 먼저 보여줄 식별 제목 (실제 채팅 주제/창 제목 우선)
    var displayTitle: String {
        if let topic = chatTopic?.trimmingCharacters(in: .whitespacesAndNewlines), !topic.isEmpty {
            return topic
        }
        if let proj = projectName, !proj.isEmpty {
            return "\(name) · \(proj)"
        }
        return name
    }

    /// 포커스 버튼에 표시할 직관적인 액션 라벨
    var focusActionLabel: String {
        return "이동"
    }

    var focusActionIcon: String {
        switch sourceKind {
        case .browserTab: return "safari"
        case .desktopApp: return "macwindow"
        case .cli: return "terminal"
        }
    }

    var focusActionTooltip: String {
        if vendor == .orca { return "Orca 앱으로 이동합니다." }
        switch sourceKind {
        case .browserTab: return "이 채팅이 열려 있는 \(browserName ?? "브라우저") 탭으로 이동합니다."
        case .desktopApp: return "\(name) 앱 창으로 이동합니다."
        case .cli: return "이 CLI 에이전트가 실행 중인 터미널 창으로 이동합니다."
        }
    }
}

struct DetectedLocalSession: Identifiable, Hashable, Sendable {
    let id: String
    let vendor: AgentVendor
    let title: String
    let projectName: String
    let lastPrompt: String?
    let path: String
    let modifiedAt: Date
    var sessionId: String? = nil
    var turn = ChatTurnPreview()
    var isDesktopRecording = false
    var isOrcaRecording = false
    var latestReplyCompletedAt: Date? = nil
    var activity = SessionActivity()

    var conversationKey: String {
        if let sessionId, let uuid = UUID(uuidString: sessionId) {
            return "\(vendor.rawValue):\(uuid.uuidString)"
        }
        return "\(vendor.rawValue):\(id)"
    }

    var canResumeCLI: Bool {
        guard let sessionId, UUID(uuidString: sessionId) != nil, path.hasPrefix("/") else { return false }
        if vendor == .gemini {
            guard GeminiSessionReader.workDirectory(for: URL(fileURLWithPath: id)) == path else { return false }
        }
        guard !path.contains("/.codex/sessions/"), !path.contains("/.claude/projects/"), !path.contains("/.gemini/tmp/") else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

enum ChatSessionStatus: String, Codable, CaseIterable, Identifiable {
    case running = "진행 중"
    case waiting = "응답 대기"
    case paused = "일시정지"
    case done = "완료"
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .running: return .green
        case .waiting: return .orange
        case .paused: return .gray
        case .done: return .blue
        }
    }
}

struct ChatSession: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var vendor: AgentVendor
    var sourceLabel: String = ""
    var status: ChatSessionStatus
    var workspacePath: String
    var linkURL: String
    var notes: String
    var nextStep: String = ""
    var elapsedSeconds: Int = 0
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(title: String, vendor: AgentVendor, sourceLabel: String = "", status: ChatSessionStatus, workspacePath: String, linkURL: String, notes: String, nextStep: String = "") {
        self.title = title
        self.vendor = vendor
        self.sourceLabel = sourceLabel
        self.status = status
        self.workspacePath = workspacePath
        self.linkURL = linkURL
        self.notes = notes
        self.nextStep = nextStep
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        vendor = try values.decode(AgentVendor.self, forKey: .vendor)
        sourceLabel = try values.decodeIfPresent(String.self, forKey: .sourceLabel) ?? ""
        status = try values.decode(ChatSessionStatus.self, forKey: .status)
        workspacePath = try values.decode(String.self, forKey: .workspacePath)
        linkURL = try values.decode(String.self, forKey: .linkURL)
        notes = try values.decode(String.self, forKey: .notes)
        nextStep = try values.decodeIfPresent(String.self, forKey: .nextStep) ?? ""
        elapsedSeconds = try values.decodeIfPresent(Int.self, forKey: .elapsedSeconds) ?? 0
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }
}

struct PromptSnippet: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var tag: String
    var body: String

    static let defaults: [PromptSnippet] = [
        PromptSnippet(title: "멀티 에이전트 코드 리뷰", tag: "개발", body: "변경된 diff에서 버그 가능성, 성능 병목, 누락된 엣지 케이스만 우선순위별로 5줄 이내로 짚어줘."),
        PromptSnippet(title: "에이전트 간 핸드오프 요약", tag: "핸드오프", body: "지금까지 결정된 사항, 수정한 파일 목록, 남은 할 일 3가지를 다른 AI 에이전트에 바로 붙여넣을 수 있게 마크다운으로 요약해줘.")
    ]
}

struct WorkspaceGroup: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var description: String
    var iconName: String
    var accentHex: String
    var appIDs: [UUID]
    var accentColor: Color { Color(hex: accentHex) ?? .accentColor }
}
