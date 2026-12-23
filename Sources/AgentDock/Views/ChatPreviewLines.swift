import SwiftUI

struct ChatPreviewLines: View {
    let proc: AgentProcess
    var scale: CGFloat = 1
    var isHUD = false
    var lineLimit = 2
    var openRecording: (() -> Void)? = nil

    private var secondary: Color { isHUD ? .white.opacity(0.72) : .secondary }

    private var recentSource: String {
        if proc.sourceKind == .cli { return "프로젝트 최근 대화" }
        return proc.recentChatFromDesktop ? "최근 데스크톱 대화" : "최근 로컬 대화"
    }

    var body: some View {
        if !proc.chatTurn.isEmpty {
            VStack(alignment: .leading, spacing: 4 * scale) {
                if let title = proc.recentChatTitle {
                    if let openRecording {
                        Button(action: openRecording) {
                            Label("\(recentSource) · \(title)", systemImage: "arrow.up.right")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(proc.vendor.accentColor)
                        .lineLimit(1)
                        .font(.system(size: 11 * scale, weight: .semibold))
                    } else {
                        Text("\(recentSource) · \(title)")
                            .font(.system(size: isHUD ? 12 * scale : 11 * scale, weight: .semibold))
                            .foregroundStyle(secondary)
                            .lineLimit(1)
                    }
                }
                if let question = proc.chatTurn.question { line("질문", question) }
                if proc.chatTurn.answerHasImage {
                    line("답변", proc.chatTurn.answer ?? "생성된 이미지", hasImage: true)
                } else if let answer = proc.chatTurn.answer {
                    line("답변", answer)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ label: String, _ text: String, hasImage: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
            Text(label)
                .font(.system(size: isHUD ? 14 * scale : 12 * scale, weight: .semibold))
                .foregroundStyle(secondary)
                .fixedSize()
            if hasImage {
                Image(systemName: "photo")
                    .font(.system(size: 12 * scale))
                    .foregroundStyle(secondary)
                    .accessibilityLabel("이미지 포함")
            }
            Text(text)
                .font(.system(size: isHUD ? 15 * scale : 12 * scale))
                .foregroundStyle(isHUD ? .white : .primary)
                .lineLimit(lineLimit)
                .textSelection(.enabled)
        }
    }
}
