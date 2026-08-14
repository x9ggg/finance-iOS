import SwiftUI
import UIKit

struct AgentAPIKeySheetIdentity: Identifiable, Hashable {
    let id: UUID

    init(id: UUID = UUID()) {
        self.id = id
    }
}

@MainActor
final class AgentAPIKeyDraftModel: ObservableObject {
    let id: UUID
    @Published var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            forgetTestResult()
        }
    }
    @Published var isRevealed = false
    @Published var testPresentation: AgentConnectionTestPresentation = .idle
    @Published private(set) var isTesting = false

    private var testGeneration = 0

    init(id: UUID = UUID()) {
        self.id = id
    }

    var canSave: Bool {
        AgentAPIKeyDraft.canSave(draft, isTesting: isTesting)
    }

    var canTest: Bool {
        AgentAPIKeyDraft.canSave(draft, isTesting: isTesting)
    }

    func clearDraft() {
        draft = ""
    }

    func cancelTesting() {
        testGeneration += 1
        isTesting = false
        if testPresentation == .inProgress {
            testPresentation = .idle
        }
    }

    func testConnection(baseURL: String, provider: ProviderKind) async {
        guard !isTesting else { return }
        testGeneration += 1
        let generation = testGeneration

        switch AgentConnectionTestRequest.prepare(
            draft: draft,
            baseURL: baseURL,
            provider: provider
        ) {
        case .failure(let outcome):
            adopt(.finished(outcome), generation: generation)
        case .success(let prepared):
            adopt(.inProgress, generation: generation)
            let outcome = await AgentConnectionTester.perform(prepared)
            guard !Task.isCancelled else { return }
            let current = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == prepared.token else { return }
            adopt(.finished(outcome), generation: generation)
        }
    }

    private func forgetTestResult() {
        testGeneration += 1
        isTesting = false
        if testPresentation != .idle {
            testPresentation = .idle
        }
    }

    private func adopt(_ presentation: AgentConnectionTestPresentation, generation: Int) {
        guard generation == testGeneration else { return }
        testPresentation = presentation
        isTesting = presentation == .inProgress
    }
}

struct AgentAPIKeySheetView: View {
    @EnvironmentObject private var store: AgentSettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft: AgentAPIKeyDraftModel

    init(identity: AgentAPIKeySheetIdentity) {
        _draft = StateObject(wrappedValue: AgentAPIKeyDraftModel(id: identity.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("API Key")
                    .font(DesignTypography.text(size: 16, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)

                providerRow
                draftRow

                HStack(spacing: 10) {
                    sheetButton(
                        title: draft.isTesting ? "测试中" : "测试连接",
                        identifier: "settings.button.smart-analysis.api-key.test",
                        enabled: draft.canTest
                    ) {
                        Task { await draft.testConnection(baseURL: store.baseURL, provider: store.providerKind) }
                    }
                    sheetButton(
                        title: "存入钥匙串",
                        identifier: "settings.button.smart-analysis.api-key.save",
                        enabled: draft.canSave
                    ) {
                        saveDraft()
                    }
                }

                statusBlock

                if let failure = store.apiKeySaveFailure, !failure.isEmpty {
                    Text(LocalizedStringKey(failure))
                        .font(DesignTypography.text(size: 12))
                        .foregroundStyle(DesignTokens.amber)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings.note.smart-analysis.api-key.save-failure")
                }

                Text("API Key 存入本机钥匙串：仅在设备解锁时可访问，仅限本机，不会同步到 iCloud 或进入备份。")
                    .font(DesignTypography.text(size: 11))
                    .foregroundStyle(DesignTokens.fg3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.note.smart-analysis.api-key.sheet-footnote")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
        }
        .background(DesignTokens.bg)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.sheet.smart-analysis.api-key")
        .onDisappear {
            draft.cancelTesting()
        }
    }

    private var providerRow: some View {
        HStack(spacing: 12) {
            Text("服务商")
                .font(DesignTypography.text(size: 14, weight: .medium))
                .foregroundStyle(DesignTokens.fg)
            Spacer(minLength: 8)
            Text(LocalizedStringKey(store.providerKind.displayName))
                .font(DesignTypography.text(size: 12))
                .foregroundStyle(DesignTokens.fg2)
                .lineLimit(1)
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("服务商"))
        .accessibilityValue(Text(LocalizedStringKey(store.providerKind.displayName)))
        .accessibilityIdentifier("settings.label.smart-analysis.api-key.provider")
    }

    private var draftRow: some View {
        HStack(spacing: 8) {
            Group {
                if draft.isRevealed {
                    TextField(text: $draft.draft, prompt: draftPrompt) {
                        Text("API Key")
                    }
                } else {
                    SecureField(text: $draft.draft, prompt: draftPrompt) {
                        Text("API Key")
                    }
                }
            }
            .font(DesignTypography.number(size: 13))
            .foregroundStyle(DesignTokens.fg)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .textContentType(nil as UITextContentType?)
            .submitLabel(.done)
            .disabled(draft.isTesting)
            .accessibilityLabel(Text("API Key"))
            .accessibilityIdentifier("settings.field.smart-analysis.api-key.draft")

            Button {
                draft.isRevealed.toggle()
            } label: {
                Image(systemName: draft.isRevealed ? "eye.slash" : "eye")
                    .font(DesignTypography.text(size: 15, weight: .medium))
                    .foregroundStyle(DesignTokens.acc)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(draft.isRevealed ? "隐藏密钥" : "显示密钥"))
            .accessibilityIdentifier("settings.button.smart-analysis.api-key.reveal")

            Button {
                draft.clearDraft()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(DesignTypography.text(size: 15, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("清空"))
            .accessibilityIdentifier("settings.button.smart-analysis.api-key.clear")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(DesignTokens.raised)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var draftPrompt: Text {
        if store.credentialStatus.exists, let mask = store.credentialStatus.mask, !mask.isEmpty {
            return Text(verbatim: mask)
        }
        return Text("粘贴或输入 API Key")
    }

    @ViewBuilder
    private var statusBlock: some View {
        if let message = draft.testPresentation.message {
            AgentSettingsFailureText.localized(message)
                .font(DesignTypography.text(size: 12))
                .foregroundStyle(statusColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(draft.testPresentation.accessibilityIdentifier)
                .accessibilityValue(Text(verbatim: draft.testPresentation.accessibilityValue))
        }
    }

    private var statusColor: Color {
        switch draft.testPresentation {
        case .idle:
            return DesignTokens.fg2
        case .inProgress:
            return DesignTokens.fg2
        case .finished(.success):
            return DesignTokens.acc
        case .finished:
            return DesignTokens.amber
        }
    }

    private func sheetButton(
        title: LocalizedStringKey,
        identifier: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(DesignTypography.text(size: 14, weight: .semibold))
                .foregroundStyle(enabled ? DesignTokens.acc : DesignTokens.fg3)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(DesignTokens.raised)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier(identifier)
    }

    private func saveDraft() {
        guard draft.canSave else { return }
        if store.saveAPIKey(draft.draft) {
            dismiss()
        }
    }
}
