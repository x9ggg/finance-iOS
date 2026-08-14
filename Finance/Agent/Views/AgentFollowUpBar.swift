import SwiftUI

struct AgentFollowUpTurn: Identifiable, Equatable {
    let id: String
    var userText: String
    var assistantText: String
    var isPeerComparison: Bool
}

struct AgentFollowUpTranscript: View {
    let turns: [AgentFollowUpTurn]
    let streamingText: String
    let showsPeerNotice: Bool
    let remainingSuggestions: [AgentFollowUpSuggestion]
    let isStreaming: Bool
    let onAsk: (AgentFollowUpSuggestion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("追问")
                .font(DesignTypography.text(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            if showsPeerNotice {
                Text(AgentFollowUpCopy.crossSectionNotice)
                    .font(DesignTypography.text(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("agent.followup.cross-section")
            }
            ForEach(Array(turns.enumerated()), id: \.element.id) { _, turn in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: turn.userText)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                    if !turn.assistantText.isEmpty {
                        Text(turn.assistantText)
                            .font(DesignTypography.text(size: 13, weight: .regular))
                            .foregroundStyle(DesignTokens.fg)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    if turn.isPeerComparison {
                        Text(AgentFollowUpCopy.crossSectionNotice)
                            .font(DesignTypography.text(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .contain)
            }
            if isStreaming {
                Text(streamingText)
                    .font(DesignTypography.text(size: 13, weight: .regular))
                    .foregroundStyle(DesignTokens.fg)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("agent.followup.stream")
            }
            if !remainingSuggestions.isEmpty, !isStreaming {
                suggestionChips
            }
        }
    }

    private var suggestionChips: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(remainingSuggestions) { item in
                Button {
                    onAsk(item)
                } label: {
                    Text(verbatim: item.text)
                        .font(DesignTypography.text(size: 12, weight: .medium))
                        .foregroundStyle(DesignTokens.acc)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DesignTokens.accSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(DesignTokens.acc, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityLabel(Text(verbatim: item.text))
                .accessibilityIdentifier(item.accessibilityIdentifier)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct AgentFollowUpInputBar: View {
    @Binding var draft: String
    var isEnabled: Bool
    var placeholder: LocalizedStringKey = "继续追问"
    var onSubmit: () -> Void

    private var canSend: Bool {
        isEnabled && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $draft, axis: .vertical)
                .font(DesignTypography.text(size: 13, weight: .regular))
                .foregroundStyle(DesignTokens.fg)
                .lineLimit(1...4)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.send)
                .onSubmit(onSubmit)
                .disabled(!isEnabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(DesignTokens.raised)
                .clipShape(Capsule())
                .accessibilityIdentifier("agent.followup.input")

            Button(action: onSubmit) {
                Image(systemName: "arrow.up")
                    .font(DesignTypography.text(size: 15, weight: .bold))
                    .foregroundStyle(DesignTokens.accInk)
                    .frame(width: 36, height: 36)
                    .background(canSend ? DesignTokens.acc : DesignTokens.fg3)
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(Text("发送"))
            .accessibilityIdentifier("agent.followup.send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(DesignTokens.panel)
        .overlay(alignment: .top) {
            AppHairlineDivider()
        }
        .accessibilityElement(children: .contain)
    }
}
