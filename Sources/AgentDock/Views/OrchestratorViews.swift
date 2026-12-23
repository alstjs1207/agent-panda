import AppKit
import SwiftUI

struct AgentUsageSectionView: View {
    @EnvironmentObject var monitor: ProcessMonitor

    private let orderedVendors: [AgentVendor] = [.claude, .codex, .gemini]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("에이전트별 한도 사용률").font(.headline)
                Text("Claude·Codex 주간 / Gemini 5시간")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()

                Button {
                    monitor.refreshQuotaUsage(force: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2)
                        Text(monitor.isReloadingUsage ? "갱신 중…" : "새로고침")
                            .font(.caption)
                    }
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(monitor.isReloadingUsage)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
                ForEach(orderedVendors, id: \.self) { vendor in
                    let quota = monitor.quotaUsage(for: vendor)
                    let pct = quota.usedPercent
                    let share = Double(pct) / 100.0
                    let barColor: Color = pct >= 80 ? .orange : vendor.accentColor

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 7) {
                            VendorIconView(vendor: vendor, size: 24)
                            Text(vendor.rawValue)
                                .font(.subheadline.bold())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(quota.windowLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 7).padding(.vertical, 2.5)
                                .background(
                                    (quota.isFiveHourWindow ? Color.blue : Color.secondary).opacity(0.16),
                                    in: Capsule()
                                )
                                .foregroundStyle(quota.isFiveHourWindow ? Color.blue : Color.secondary)
                            Spacer(minLength: 4)
                            Text(quota.percentLabel)
                                .font(.system(size: 22, weight: .heavy, design: .monospaced))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(quota.isOfficialQuota && pct > 0 ? barColor : .secondary)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                if quota.isOfficialQuota && share > 0 {
                                    Capsule().fill(barColor)
                                        .frame(width: max(6, geo.size.width * share))
                                }
                            }
                        }
                        .frame(height: 8)

                        HStack {
                            Text(quota.statusLabel)
                                .lineLimit(1)
                            Spacer()
                            if quota.isOfficialQuota {
                                Text("\(quota.remainingPercent)% 남음")
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        if vendor == .gemini {
                            if let percent = quota.weeklyUsedPercent {
                                Text("주간 \(percent)% 사용" + (!quota.isStale ? quota.weeklyResetText.map { " · \($0)" } ?? "" : ""))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Gemini 설정에서 ‘사용량 한도’를 열면 표시됩니다.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Link("웹에서 사용량 확인", destination: GeminiAppUsage.website).font(.caption)
                        }
                    }
                    .padding(14)
                    .interactiveCard(cornerRadius: 15, accent: barColor)
                }
            }
        }
        .onAppear { monitor.refreshQuotaUsage(force: false) }
    }
}

struct NewAgentSessionSheet: View {
    @Environment(\.dismiss) var dismiss
    @State private var selectedCLI: String = "claude"
    @AppStorage("lastAgentWorkingDirectory") private var directory: String = ""
    @State private var useWorktree: Bool = false
    @State private var branchName: String = "agent/task-\(UUID().uuidString.prefix(8).lowercased())"
    @State private var initialPrompt: String = ""
    @State private var isStarting = false
    @State private var launchError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("새 AI 세션 실행 (Worktree · 프롬프트)", systemImage: "paperplane.fill")
                    .font(.headline)
                Spacer()
                Button("닫기") { dismiss() }.disabled(isStarting)
            }

            HStack(spacing: 10) {
                Picker("에이전트", selection: $selectedCLI) {
                    Text("Claude Code CLI").tag("claude")
                    Text("Codex CLI").tag("codex")
                    Text("Gemini CLI").tag("gemini")
                }
                .frame(width: 190)

                TextField("작업 폴더 경로", text: $directory)
                    .textFieldStyle(.roundedBorder)

                Button("폴더") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url {
                        directory = url.path
                    }
                }
            }

            Toggle("독립 Git Worktree로 격리 실행 (브랜치 충돌 방지)", isOn: $useWorktree)

            if useWorktree {
                TextField("새 브랜치명", text: $branchName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("초기 프롬프트 (선택 · 비우면 대화형 모드 실행)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $initialPrompt)
                    .font(.body)
                    .frame(height: 90)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
            }

            if let launchError {
                Label(launchError, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if isStarting { ProgressView().controlSize(.small) }
                Button(isStarting ? "시작 확인 중…" : "터미널에서 실행", action: startSession)
                    .buttonStyle(.borderedProminent)
                    .disabled(isStarting)
            }
        }
        .padding(20)
        .frame(width: 520)
        .interactiveDismissDisabled(isStarting)
    }

    private func startSession() {
        guard !isStarting, let cli = AgentCLI(rawValue: selectedCLI) else { return }
        let request = AgentSessionRequest(cli: cli, directory: directory, prompt: initialPrompt, useWorktree: useWorktree, branch: branchName)
        launchError = nil
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try AgentSessionLauncher.launch(request)
                }.value
                dismiss()
            } catch {
                launchError = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
}
