import SwiftUI

struct AgentAnalysisTarget: Identifiable, Hashable {
    var security: SecurityID
    var name: String
    var id: String { security.id }
}

struct AgentCommonCodeShortcut: Identifiable {
    var code: String
    var id: String { code }
}

enum AgentCommonCodeShortcuts {
    static let all: [AgentCommonCodeShortcut] = [
        AgentCommonCodeShortcut(code: "000001"),
        AgentCommonCodeShortcut(code: "600000"),
        AgentCommonCodeShortcut(code: "600519"),
        AgentCommonCodeShortcut(code: "000858"),
    ]
}

struct AgentCodeMatch: Equatable {
    var security: SecurityID
    var name: String
    var changePercent: Double?
}

struct AgentCodeInputView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore
    @EnvironmentObject private var watchlist: WatchlistStore

    @State private var digits = ""
    @State private var match: AgentCodeMatch?
    @State private var missMessage: String?
    @State private var matchGeneration = 0
    @State private var analysisTarget: AgentAnalysisTarget?
    @State private var showsSearchPicker = false
    @State private var showsHistory = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                cells
                if let match {
                    matchRow(match)
                } else if let missMessage {
                    Text(LocalizedStringKey(missMessage))
                        .font(DesignTypography.text(size: 12, weight: .medium))
                        .foregroundStyle(DesignTokens.amber)
                        .accessibilityIdentifier("agent.code.miss")
                }

                shortcuts
                searchEntry
                keypad

                Button {
                    guard let match, match.security.code == digits else { return }
                    analysisTarget = AgentAnalysisTarget(security: match.security, name: match.name)
                } label: {
                    Text("开始分析")
                        .font(DesignTypography.text(size: 14, weight: .bold))
                        .foregroundStyle(DesignTokens.accInk)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(DesignTokens.acc)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(match == nil || match?.security.code != digits)
                .accessibilityIdentifier("agent.code.continue")

                Text("\(agentSettings.providerKind.displayName) · \(agentSettings.model)")
                    .font(DesignTypography.number(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text("当前服务商与模型"))
                    .accessibilityIdentifier("agent.code.footer.provider")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(DesignTokens.bg)
        .appDetailChrome(title: Text("输入股票代码"), subtitle: Text("智能分析"), identifier: "agent-code") {
            Button {
                showsHistory = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(DesignTypography.text(size: 14, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .frame(width: 34, height: 34)
                    .background(DesignTokens.raised)
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("分析历史"))
            .accessibilityIdentifier("agent.code.history")
        }
        .navigationDestination(item: $analysisTarget) { target in
            AgentAnalysisFlowView(security: target.security, name: target.name)
        }
        .sheet(isPresented: $showsHistory) {
            AgentHistoryListView(initialSecurityFilter: nil) { security, label in
                analysisTarget = AgentAnalysisTarget(security: security, name: label)
            }
            .environmentObject(settings)
        }
        .fullScreenCover(isPresented: $showsSearchPicker) {
            SearchView { security, name in
                analysisTarget = AgentAnalysisTarget(security: security, name: name)
                showsSearchPicker = false
            }
            .environmentObject(settings)
            .environmentObject(watchlist)
        }
        .accessibilityIdentifier("agent.code.page")
    }

    private var cells: some View {
        HStack(spacing: 8) {
            ForEach(0..<6, id: \.self) { index in
                let glyph = index < digits.count
                    ? String(digits[digits.index(digits.startIndex, offsetBy: index)])
                    : ""
                Text(glyph)
                    .font(DesignTypography.number(size: 22, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(DesignTokens.raised)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityIdentifier("agent.code.cell.\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.code.cells")
    }

    private func matchRow(_ match: AgentCodeMatch) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(match.name)
                    .font(DesignTypography.text(size: 15, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Text(verbatim: "\(AgentViewsSemanticLocalizer.marketDisplayName(match.security.market, locale: locale)) · \(match.security.code)")
                    .font(DesignTypography.number(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
            }
            Spacer()
            Text(Format.percent(match.changePercent))
                .font(DesignTypography.number(size: 15, weight: .semibold))
                .foregroundStyle(UpDownColor.for_(match.changePercent))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("agent.code.match")
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 8) {
            AppSectionCaption("常用代码")
            HStack(spacing: 8) {
                ForEach(AgentCommonCodeShortcuts.all) { item in
                    Button(item.code) {
                        applyShortcut(item.code)
                    }
                    .font(DesignTypography.number(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.acc)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(DesignTokens.accSoft)
                    .clipShape(Capsule())
                    .accessibilityLabel(Text("常用代码 \(item.code)"))
                    .accessibilityIdentifier("agent.code.shortcut.\(item.code)")
                }
            }
        }
    }

    private var searchEntry: some View {
        Button {
            showsSearchPicker = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text("搜索港股 / 美股")
            }
            .font(DesignTypography.text(size: 13, weight: .semibold))
            .foregroundStyle(DesignTokens.acc)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DesignTokens.accSoft)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("搜索港股 / 美股"))
        .accessibilityIdentifier("agent.code.search")
    }

    private var keypad: some View {
        VStack(spacing: 8) {
            keypadRow(["1", "2", "3"])
            keypadRow(["4", "5", "6"])
            keypadRow(["7", "8", "9"])
            HStack(spacing: 8) {
                keypadKey(title: "C", identifier: "agent.keypad.clear", label: "清除") {
                    clearDigits()
                }
                keypadKey(title: "0", identifier: "agent.keypad.digit.0", label: "0") {
                    appendDigit("0")
                }
                keypadKey(title: "⌫", identifier: "agent.keypad.backspace", label: "退格") {
                    backspace()
                }
            }
        }
    }

    private func keypadRow(_ keys: [String]) -> some View {
        HStack(spacing: 8) {
            ForEach(keys, id: \.self) { key in
                keypadKey(title: key, identifier: "agent.keypad.digit.\(key)", label: LocalizedStringKey(key)) {
                    appendDigit(key)
                }
            }
        }
    }

    private func keypadKey(
        title: String,
        identifier: String,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(DesignTypography.number(size: 20, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(DesignTokens.raised)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(identifier)
    }

    private func appendDigit(_ digit: String) {
        guard digits.count < 6 else { return }
        digits.append(digit)
        if digits.count == 6 {
            Task { await resolveMatch(for: digits) }
        } else {
            clearMatch()
        }
    }

    private func backspace() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
        clearMatch()
    }

    private func clearDigits() {
        digits = ""
        clearMatch()
    }

    private func applyShortcut(_ code: String) {
        clearMatch()
        digits = String(code.prefix(6))
        Task { await resolveMatch(for: digits) }
    }

    private func clearMatch() {
        matchGeneration += 1
        match = nil
        missMessage = nil
    }

    private func resolveMatch(for code: String) async {
        matchGeneration += 1
        let generation = matchGeneration
        guard let security = SecurityID.parse(code) else {
            guard generation == matchGeneration, digits == code else { return }
            match = nil
            missMessage = "未找到该代码"
            return
        }
        do {
            let quotes = try await settings.repository.quotes(for: [security])
            guard generation == matchGeneration, digits == code else { return }
            if let quote = quotes.first(where: { $0.security == security }) {
                match = AgentCodeMatch(
                    security: security,
                    name: quote.name,
                    changePercent: quote.changePercent
                )
                missMessage = nil
            } else {
                match = nil
                missMessage = "未找到该代码"
            }
        } catch {
            guard generation == matchGeneration, digits == code else { return }
            match = nil
            missMessage = error.localizedDescription
        }
    }
}
