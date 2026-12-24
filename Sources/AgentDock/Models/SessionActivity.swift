import Foundation

struct SessionActivity: Hashable, Sendable {
    var state: AgentActivityState = .unknown
    var updatedAt: Date? = nil
    var startedAt: Date? = nil
    var turnID: String? = nil

    mutating func record(_ state: AgentActivityState, at date: Date?, turnID: String? = nil, startsTurn: Bool = false) {
        guard let date else { self = SessionActivity(); return }
        guard date >= (updatedAt ?? .distantPast) else { return }
        if !startsTurn, let current = self.turnID, let turnID, current != turnID { return }
        if startsTurn {
            self.turnID = turnID
            startedAt = date
        } else if self.turnID == nil {
            self.turnID = turnID
        }
        self.state = state
        updatedAt = date
    }

    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return (try? Date(text, strategy: .iso8601.time(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }
}

enum SessionActivityResolver {
    static func apply(_ session: DetectedLocalSession, to process: AgentProcess, now: Date = Date()) -> AgentProcess {
        var result = process
        var activity = session.activity
        if activity.state.isLiveWork, process.elapsedSeconds < Int.max {
            let hostStarted = now.addingTimeInterval(-Double(process.elapsedSeconds) - 5)
            if (activity.startedAt ?? activity.updatedAt ?? .distantPast) < hostStarted {
                // An unclosed turn from a previous process lifetime is not evidence of current work.
                activity = SessionActivity()
            }
        }
        result.activityState = activity.state
        result.sessionActivity = activity
        result.activitySessionKey = session.conversationKey
        result.lastActiveAt = activity.updatedAt ?? .distantPast
        return result
    }

    // Only expand recordings belonging to a running desktop host and started during its lifetime.
    // Old logs, project-only matches and CLI recordings never impersonate a live desktop conversation.
    static func hudProcesses(_ processes: [AgentProcess], sessions: [DetectedLocalSession], now: Date) -> [AgentProcess] {
        var result = processes
        var represented = Set(processes.compactMap(\.activitySessionKey))
        for session in sessions where (session.isDesktopRecording || session.isOrcaRecording) && session.sessionId != nil {
            if session.activity.state.isTerminal {
                guard let updatedAt = session.activity.updatedAt,
                      now.timeIntervalSince(updatedAt) >= -5,
                      now.timeIntervalSince(updatedAt) <= 300 else { continue }
            }
            guard !represented.contains(session.conversationKey),
                  session.activity.state.isLiveWork || session.activity.state.isTerminal,
                  let started = session.activity.startedAt,
                  let host = processes.first(where: {
                      $0.vendor == (session.isOrcaRecording ? .orca : session.vendor)
                        && $0.sourceKind == .desktopApp
                        && $0.elapsedSeconds < Int.max
                        && started >= now.addingTimeInterval(-Double($0.elapsedSeconds) - 5)
                  }) else { continue }
            var copy = host
            copy = apply(session, to: copy, now: now)
            copy = copy.withConversation(session)
            result.append(copy)
            represented.insert(session.conversationKey)
        }
        return result
    }
}

extension AgentProcess {
    func withConversation(_ session: DetectedLocalSession) -> AgentProcess {
        var copy = self
        copy.id = "\(id):\(session.conversationKey)"
        copy.chatTopic = session.title
        copy.linkedSession = session
        copy.isLinkedToLiveSession = true
        copy.chatTurn = session.turn
        copy.recentChatTitle = nil
        return copy
    }
}
