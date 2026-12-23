import SwiftUI

enum GeminiChatSource: Identifiable, Sendable {
    case local(DetectedLocalSession)

    var id: String {
        switch self {
        case .local(let item): return item.id
        }
    }

    var title: String {
        switch self {
        case .local(let item): return item.title
        }
    }

    func messages() throws -> [GeminiMessage] {
        switch self {
        case .local(let item): return try GeminiSessionReader.read(URL(fileURLWithPath: item.id)).messages
        }
    }
}

struct GeminiTranscriptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let source: GeminiChatSource
    @State private var messages: [GeminiMessage] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var refreshID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(source.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Button("다시 읽기") { refreshID = UUID() }.disabled(isLoading)
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Divider()
            if isLoading {
                ProgressView("대화 읽는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError {
                ContentUnavailableView("대화를 읽을 수 없습니다", systemImage: "exclamationmark.bubble", description: Text(loadError))
            } else if messages.isEmpty {
                ContentUnavailableView("기록된 메시지가 없습니다", systemImage: "bubble.left")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(messages) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.isUser ? "나" : "Gemini")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                Text(item.text).textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 580, minHeight: 440)
        .task(id: refreshID) {
            isLoading = true
            loadError = nil
            do {
                messages = try await Task.detached(priority: .userInitiated) { [source] in try source.messages() }.value
            } catch {
                loadError = error.localizedDescription
            }
            isLoading = false
        }
    }
}
