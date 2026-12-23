import SwiftUI

// Visual state is derived from the displayed conversation, never a vendor-wide completion.
enum HUDActivityState: Equatable {
    case working, waiting, completed, interrupted, failed, unknown, idle, offline

    static func resolve(process: AgentProcess?) -> Self {
        guard let process else { return .offline }
        switch process.activityState {
        case .working: return .working
        case .waiting: return .waiting
        case .completed: return .completed
        case .interrupted: return .interrupted
        case .failed: return .failed
        case .unknown: return .unknown
        case .idle: return .idle
        }
    }

    var label: String {
        switch self {
        case .working: return "진행 중"
        case .waiting: return "입력 대기"
        case .completed: return "답변 완료"
        case .interrupted: return "중단됨"
        case .failed: return "오류"
        case .unknown: return "상태 확인 불가"
        case .idle: return "대기 중"
        case .offline: return "실행 안 됨"
        }
    }

    var symbol: String {
        switch self {
        case .working: return "sparkles"
        case .waiting: return "hourglass"
        case .completed: return "checkmark.circle.fill"
        case .interrupted: return "stop.circle"
        case .failed: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        case .idle: return "pause.circle"
        case .offline: return "power"
        }
    }

    func tint(accent: Color) -> Color {
        switch self {
        case .working: return accent
        case .waiting: return .orange
        case .completed: return .green
        case .interrupted: return .yellow
        case .failed: return .red
        case .unknown, .idle, .offline: return .white.opacity(0.35)
        }
    }
}

struct HUDActivityBorder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: HUDActivityState
    let accent: Color
    let scale: CGFloat
    let completion: Date?

    private var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
    }

    var body: some View {
        let color = state.tint(accent: accent)
        ZStack {
            outline.strokeBorder(color.opacity(state == .offline ? 0.3 : 0.65), lineWidth: 1.5 * scale)
            switch state {
            case .working:
                if reduceMotion {
                    outline.strokeBorder(color, lineWidth: 3 * scale)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                        let seconds = context.date.timeIntervalSinceReferenceDate
                        let angle = seconds.truncatingRemainder(dividingBy: 2.4) / 2.4 * 360
                        let glow = 0.65 + 0.35 * sin(seconds * .pi * 2 / 1.2)
                        outline.strokeBorder(
                            AngularGradient(
                                colors: [color.opacity(0.1), color.opacity(0.15), color, .white, color.opacity(0.1)],
                                center: .center,
                                startAngle: .degrees(angle), endAngle: .degrees(angle + 360)
                            ), lineWidth: 3 * scale
                        )
                        .shadow(color: color.opacity(glow), radius: 7 * scale)
                    }
                }
            case .waiting, .idle:
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 15)) { context in
                        let seconds = context.date.timeIntervalSinceReferenceDate
                        let breath = (sin(seconds * .pi * 2 / 3.2) + 1) / 2
                        outline.strokeBorder(color.opacity(0.2 + 0.6 * breath), lineWidth: 2 * scale)
                            .scaleEffect(1 + 0.008 * breath)
                            .shadow(color: color.opacity(0.3 * breath), radius: 5 * scale)
                    }
                }
            case .completed:
                if !reduceMotion {
                    HUDCompletionRing(color: color, scale: scale)
                        .id(completion)
                }
            case .offline, .unknown, .interrupted, .failed:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct HUDCompletionRing: View {
    let color: Color
    let scale: CGFloat
    @State private var expanded = false

    var body: some View {
        RoundedRectangle(cornerRadius: 24 * scale, style: .continuous)
            .strokeBorder(color, lineWidth: 3 * scale)
            .shadow(color: color.opacity(0.7), radius: 8 * scale)
            .scaleEffect(expanded ? 1.025 : 1)
            .opacity(expanded ? 0 : 0.9)
            .onAppear {
                withAnimation(.easeOut(duration: 1.2)) { expanded = true }
            }
    }
}
