import Foundation

struct CompanionProposal: Identifiable, Equatable {
    enum Kind: String {
        case waiting, completed, failed, interrupted

        var priority: Int {
            switch self {
            case .waiting: return 0
            case .failed, .interrupted: return 1
            case .completed: return 2
            }
        }

        var heading: String {
            switch self {
            case .waiting: return "결정이 필요해"
            case .completed: return "작업이 끝났어"
            case .failed: return "작업에 문제가 생겼어"
            case .interrupted: return "작업이 중단됐어"
            }
        }

        var question: String {
            switch self {
            case .waiting: return "입력을 기다리고 있어. 대화로 이동할까?"
            case .completed: return "결과를 함께 확인할까?"
            case .failed: return "어디서 막혔는지 확인할까?"
            case .interrupted: return "중단된 대화를 확인할까?"
            }
        }
    }

    let id: String
    let sessionKey: String
    let vendor: AgentVendor
    let kind: Kind
    let title: String
    let eventAt: Date
    let createdAt: Date
    let expiresAt: Date
    let isPreview: Bool

    var heading: String {
        if isPreview { return kind == .waiting ? "입력 대기 · 테스트" : "질문 화면 테스트" }
        return kind.heading
    }
    var actionLabel: String {
        if isPreview { return "HUD로 돌아가기" }
        return vendor == .orca ? "Orca 열기" : "대화 열기"
    }
    var question: String {
        if isPreview { return kind == .waiting ? kind.question : "래서판다가 여기서 질문해요." }
        if vendor == .orca { return "Orca에서 이 작업을 확인할까?" }
        return kind.question
    }

    static func preview(vendor: AgentVendor = .orca, kind: Kind = .completed, now: Date = Date()) -> Self {
        CompanionProposal(id: "companion-preview-\(vendor.rawValue)-\(kind.rawValue)-\(now.timeIntervalSince1970)", sessionKey: "companion-preview",
            vendor: vendor, kind: kind, title: "화면 표시 테스트", eventAt: now,
            createdAt: now, expiresAt: now.addingTimeInterval(20), isPreview: true)
    }

    func matches(_ process: AgentProcess) -> Bool {
        guard process.activitySessionKey == sessionKey,
              process.sessionActivity.updatedAt == eventAt else { return false }
        switch kind {
        case .waiting: return process.activityState == .waiting
        case .completed: return process.activityState == .completed
        case .failed: return process.activityState == .failed
        case .interrupted: return process.activityState == .interrupted
        }
    }
}

// A baseline is required before a transition can prompt the user. This keeps
// historical completed chats and pre-existing waits silent on app launch.
struct CompanionProposalDetector {
    private struct Observation {
        let process: AgentProcess
        let updatedAt: Date
    }

    private var previous: [String: Observation] = [:]
    private var hasBaseline = false

    mutating func reset() {
        previous.removeAll()
        hasBaseline = false
    }

    mutating func observe(_ processes: [AgentProcess], now: Date) -> [CompanionProposal] {
        var current: [String: Observation] = [:]
        for process in processes {
            guard let key = process.activitySessionKey,
                  let updatedAt = process.sessionActivity.updatedAt else { continue }
            if let existing = current[key], existing.updatedAt >= updatedAt { continue }
            current[key] = Observation(process: process, updatedAt: updatedAt)
        }
        defer { previous = current; hasBaseline = true }
        guard hasBaseline else { return [] }

        return current.compactMap { key, observation -> CompanionProposal? in
            guard let before = previous[key], before.process.activityState.isLiveWork,
                  observation.updatedAt >= before.updatedAt else { return nil }
            let state = observation.process.activityState
            let kind: CompanionProposal.Kind
            switch state {
            case .waiting where before.process.activityState == .working: kind = .waiting
            case .completed: kind = .completed
            case .failed: kind = .failed
            case .interrupted: kind = .interrupted
            default: return nil
            }
            let process = observation.process
            let title = ChatTurnPreview.snippet(process.displayTitle, limit: 72) ?? process.vendor.rawValue
            let lifetime: TimeInterval = kind == .waiting ? 600 : 300
            return CompanionProposal(
                id: "\(key)|\(kind.rawValue)|\(observation.updatedAt.timeIntervalSince1970)",
                sessionKey: key, vendor: process.vendor, kind: kind, title: title,
                eventAt: observation.updatedAt,
                createdAt: now, expiresAt: now.addingTimeInterval(lifetime), isPreview: false
            )
        }.sorted {
            if $0.kind.priority != $1.kind.priority { return $0.kind.priority < $1.kind.priority }
            return $0.id < $1.id
        }
    }
}
