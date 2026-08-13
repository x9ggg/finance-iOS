import SwiftUI

struct AgentEntryCapsule: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "sparkles")
            Text("分析")
        }
        .font(DesignTypography.text(size: 12, weight: .semibold))
        .foregroundStyle(DesignTokens.acc)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(DesignTokens.accSoft)
        .overlay(
            Capsule()
                .stroke(DesignTokens.acc, lineWidth: 1)
        )
        .clipShape(Capsule())
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
}

struct AgentEntryButton: View {
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AgentEntryCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("智能分析"))
        .accessibilityIdentifier(identifier)
    }
}
