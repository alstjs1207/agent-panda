import AppKit
import SwiftUI

@MainActor
private enum CompanionSprites {
    static let images: [String: NSImage] = {
        var result: [String: NSImage] = [:]
        for name in ["frame", "jump", "work"].flatMap({ prefix in (0..<4).map { "\(prefix)_\($0)" } }) {
            #if SWIFT_PACKAGE
            let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Companion")
            #else
            let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Companion")
            #endif
            if let url, let image = NSImage(contentsOf: url) { result[name] = image }
        }
        return result
    }()
}

private struct CompanionPandaView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()
    let kind: CompanionProposal.Kind
    let isPreview: Bool
    let size: CGFloat

    private func animation(at date: Date) -> (name: String, label: String) {
        let elapsed = max(0, date.timeIntervalSince(startedAt))
        let clip: String
        if reduceMotion && isPreview {
            clip = "frame"
        } else if isPreview {
            switch Int(elapsed / 3.6) % 3 {
            case 0: clip = "frame"
            case 1: clip = "jump"
            default: clip = "work"
            }
        } else {
            switch kind {
            case .waiting: clip = "work"
            case .completed: clip = "jump"
            case .failed, .interrupted: clip = "frame"
            }
        }
        let sequence: [Int]
        switch clip {
        case "jump": sequence = [0, 0, 1, 2, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case "work": sequence = [0, 1, 0, 2, 1, 3, 0, 1, 2, 1, 0, 3, 0, 1, 0]
        default: sequence = [0, 0, 1, 0, 0, 2, 0, 0, 3, 0, 0, 1, 0, 0]
        }
        let clipElapsed = isPreview ? elapsed.truncatingRemainder(dividingBy: 3.6) : elapsed
        let index = reduceMotion ? 0 : sequence[Int(clipElapsed / 0.24) % sequence.count]
        let label: String
        switch clip {
        case "jump": label = "점프하는 래서판다"
        case "work": label = "노트북으로 일하는 래서판다"
        default: label = "사과를 안은 래서판다"
        }
        return ("\(clip)_\(index)", label)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.24)) { context in
            let frame = animation(at: context.date)
            if let image = CompanionSprites.images[frame.name] {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .accessibilityLabel(frame.label)
            } else {
                Image(systemName: "pawprint.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.5, height: size * 0.5)
                    .frame(width: size, height: size)
                    .accessibilityLabel("래서판다")
            }
        }
    }
}

struct CompanionQuestionView: View {
    let proposal: CompanionProposal
    let size: CGSize
    let onApprove: () -> Void
    let onLater: () -> Void
    let onDismiss: () -> Void

    private var accent: Color {
        switch proposal.kind {
        case .waiting: return .orange
        case .completed: return .green
        case .failed: return .red
        case .interrupted: return .yellow
        }
    }

    private var backgroundTint: Color {
        switch proposal.vendor {
        case .codex, .claude, .orca, .gemini:
            return proposal.vendor.accentColor
        default:
            return Color(hex: "A78BFA") ?? .purple
        }
    }

    var body: some View {
        let portrait = size.height > size.width
        let scale = max(0.38, min(1.35, min(size.width / (portrait ? 540 : 960), size.height / (portrait ? 960 : 540))))
        VStack(spacing: 10 * scale) {
            HStack {
                Label("래서판다의 질문", systemImage: "bubble.left.fill")
                    .font(.system(size: 17 * scale, weight: .bold))
                    .foregroundStyle(accent)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 18 * scale, weight: .bold))
                        .frame(width: 38 * scale, height: 38 * scale)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .help("제안 닫기")
            }
            Spacer(minLength: 0)
            CompanionPandaView(kind: proposal.kind, isPreview: proposal.isPreview && proposal.kind == .completed,
                size: (portrait ? 280 : 190) * scale)
            Text(proposal.heading)
                .font(.system(size: 30 * scale, weight: .heavy))
                .foregroundStyle(.white)
            Text("\(proposal.vendor.rawValue) · \(proposal.title)")
                .font(.system(size: 17 * scale, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
            Text(proposal.question)
                .font(.system(size: 25 * scale, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            HStack(spacing: 12 * scale) {
                Button(action: onApprove) {
                    Label(proposal.actionLabel, systemImage: "arrow.up.right")
                        .frame(maxWidth: .infinity)
                        .frame(height: 48 * scale)
                }
                .buttonStyle(.plain)
                .font(.system(size: 20 * scale, weight: .heavy))
                .foregroundStyle(.black)
                .background(accent, in: RoundedRectangle(cornerRadius: 14 * scale))

                Button(action: onLater) {
                    Text("나중에")
                        .frame(maxWidth: .infinity)
                        .frame(height: 48 * scale)
                }
                .buttonStyle(.plain)
                .font(.system(size: 20 * scale, weight: .bold))
                .foregroundStyle(.white)
                .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 14 * scale))
            }
            .frame(maxWidth: 520 * scale)
        }
        .padding(24 * scale)
        .frame(width: size.width, height: size.height)
        .background {
            Color.black
                .overlay {
                    LinearGradient(colors: [backgroundTint.opacity(0.68), backgroundTint.opacity(0.30)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .overlay {
                    RadialGradient(colors: [backgroundTint.opacity(0.32), .clear], center: .center,
                        startRadius: 12, endRadius: max(size.width, size.height) * 0.65)
                }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
    }
}
