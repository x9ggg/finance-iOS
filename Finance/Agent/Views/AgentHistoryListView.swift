import SwiftUI

struct AgentHistoryListView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings

    let initialSecurityFilter: SecurityID?
    var onSelectSecurity: ((SecurityID, String) -> Void)?

    @State private var filterToCurrentSecurity: Bool
    @State private var records: [AgentTraceHistoryRecord] = []
    @State private var latestPrices: [SecurityID: Double] = [:]

    init(
        initialSecurityFilter: SecurityID? = nil,
        onSelectSecurity: ((SecurityID, String) -> Void)? = nil
    ) {
        self.initialSecurityFilter = initialSecurityFilter
        self.onSelectSecurity = onSelectSecurity
        _filterToCurrentSecurity = State(initialValue: initialSecurityFilter != nil)
    }

    private var activeFilter: SecurityID? {
        filterToCurrentSecurity ? initialSecurityFilter : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if initialSecurityFilter != nil {
                        filterToggleBar
                    }

                    if records.isEmpty {
                        Text("暂无本地分析记录")
                            .font(DesignTypography.text(.callout, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 40)
                            .accessibilityIdentifier("agent.history.empty")
                    } else {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(records) { record in
                                recordCard(record)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .background(DesignTokens.bg)
            .appDetailChrome(
                title: Text("分析历史"),
                subtitle: Text("参考计划复盘"),
                identifier: "agent-history"
            )
        }
        .dynamicTypeSize(.xSmall ... .accessibility5)
        .accessibilityIdentifier("agent.history.page")
        .task(id: filterToCurrentSecurity) {
            await reloadHistory()
        }
    }

    private var filterToggleBar: some View {
        HStack(spacing: 8) {
            filterChip(title: "仅看当前标的", selected: filterToCurrentSecurity, id: "agent.history.filter.current") {
                filterToCurrentSecurity = true
            }
            filterChip(title: "全部标的", selected: !filterToCurrentSecurity, id: "agent.history.filter.all") {
                filterToCurrentSecurity = false
            }
        }
    }

    private func filterChip(
        title: LocalizedStringKey,
        selected: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(selected ? DesignTokens.accInk : DesignTokens.fg2)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(selected ? DesignTokens.acc : DesignTokens.raised)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func recordCard(_ record: AgentTraceHistoryRecord) -> some View {
        let content = recordCardBody(record)
        if let security = record.security, let onSelectSecurity {
            Button {
                let codeLabel = security.code
                dismiss()
                onSelectSecurity(security, codeLabel)
            } label: {
                content
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("agent.history.row.\(record.runID.shortPrefix)")
        } else {
            content
                .accessibilityIdentifier("agent.history.row.\(record.runID.shortPrefix)")
        }
    }

    private func recordCardBody(_ record: AgentTraceHistoryRecord) -> some View {
        let market = record.security?.market ?? .sz
        let comparison = AgentTracePostHocComparison.evaluate(
            snapshotClose: record.snapshotClose,
            latestPrice: record.security.flatMap { latestPrices[$0] }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: AgentHistoryPresentation.securityHeader(record, locale: locale))
                    .font(DesignTypography.number(.callout, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Spacer()
                Text(verbatim: AgentHistoryPresentation.timestampText(record.startedAtUTC))
                    .font(DesignTypography.number(.caption, weight: .regular))
                    .foregroundStyle(DesignTokens.fg3)
            }

            HStack(spacing: 8) {
                Text(verbatim: AgentHistoryPresentation.planBadge(record.planSummary, locale: locale))
                    .font(DesignTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(planBadgeColor(record.planSummary))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignTokens.raised)
                    .clipShape(Capsule())

                if let diagnosis = record.diagnosis {
                    Text(verbatim: "\(AgentStage1DiagnosisPresentation.direction(diagnosis.direction, locale: locale)) · \(AgentStage1DiagnosisPresentation.cycle(diagnosis.cyclePosition, locale: locale))")
                        .font(DesignTypography.text(.caption, weight: .medium))
                        .foregroundStyle(DesignTokens.fg2)
                        .lineLimit(1)
                }

                Spacer()
                Text(verbatim: "\(record.modelID) · \(AgentHistoryPresentation.stanceText(record.decisionStance, locale: locale))")
                    .font(DesignTypography.number(.caption2, weight: .regular))
                    .foregroundStyle(DesignTokens.fg3)
                    .lineLimit(1)
            }

            if case .referencePlan(let plan) = record.planSummary {
                HStack(spacing: 12) {
                    metricCell(title: "入场价", value: Format.price(plan.entry, market: market), color: DesignTokens.fg)
                    metricCell(title: "止损价", value: Format.price(plan.stop, market: market), color: DesignTokens.fg2)
                    metricCell(title: "止盈价", value: Format.price(plan.takeProfit1, market: market), color: DesignTokens.fg2)
                }
            }

            HStack(spacing: 12) {
                metricCell(
                    title: "快照收盘",
                    value: Format.price(comparison.snapshotClose, market: market),
                    color: DesignTokens.fg2
                )
                metricCell(
                    title: "最新现价",
                    value: Format.price(comparison.latestPrice, market: market),
                    color: DesignTokens.fg
                )
                metricCell(
                    title: "事后涨跌",
                    value: Format.percent(comparison.changePercent),
                    color: UpDownColor.for_(comparison.changePercent)
                )
            }
        }
        .padding(14)
        .background(DesignTokens.panel)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DesignTokens.line, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func metricCell(title: LocalizedStringKey, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DesignTypography.text(.caption2, weight: .regular))
                .foregroundStyle(DesignTokens.fg3)
            Text(verbatim: value)
                .font(DesignTypography.number(.caption, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func planBadgeColor(_ summary: AgentTracePlanSummary) -> Color {
        switch summary {
        case .referencePlan:
            return DesignTokens.acc
        case .noPlan, .incomplete:
            return DesignTokens.amber
        }
    }

    private func reloadHistory() async {
        let loaded = AgentTraceHistoryLoader.loadRecords(filterSecurity: activeFilter)
        records = loaded
        let securities = loaded.compactMap(\.security)
        guard !securities.isEmpty else {
            latestPrices = [:]
            return
        }
        latestPrices = await AgentSnapshotLoader.latestReferencePrices(
            for: securities,
            repository: settings.repository
        )
    }
}
