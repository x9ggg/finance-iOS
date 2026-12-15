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
    @State private var selectedRunID: String?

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
            .navigationDestination(item: $selectedRunID) { runID in
                if let record = records.first(where: { $0.id == runID }) {
                    AgentHistoryDetailView(
                        record: record,
                        latestPrice: record.security.flatMap { latestPrices[$0] },
                        onAnalyzeSecurity: onSelectSecurity.flatMap { callback in
                            record.security.map { sec in
                                {
                                    selectedRunID = nil
                                    dismiss()
                                    callback(sec, sec.code)
                                }
                            }
                        },
                        onDelete: {
                            removeRecord(record)
                        }
                    )
                }
            }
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

    private func recordCard(_ record: AgentTraceHistoryRecord) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                selectedRunID = record.id
            } label: {
                recordCardBody(record)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("agent.history.row.\(record.runID.shortPrefix)")

            Button {
                removeRecord(record)
            } label: {
                Image(systemName: "trash")
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("删除记录"))
            .accessibilityIdentifier("agent.history.delete.\(record.runID.shortPrefix)")
            .padding(.top, 2)
            .padding(.trailing, 2)
        }
    }

    private func recordCardBody(_ record: AgentTraceHistoryRecord) -> some View {
        let market = record.security?.market ?? .sz
        let comparison = AgentTracePostHocComparison.evaluate(
            snapshotClose: record.snapshotClose,
            latestPrice: record.security.flatMap { latestPrices[$0] }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: AgentHistoryPresentation.securityHeader(record, locale: locale))
                    .font(DesignTypography.number(.callout, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Spacer()
                Text(verbatim: AgentHistoryPresentation.timestampText(record.startedAtUTC))
                    .font(DesignTypography.number(.caption, weight: .regular))
                    .foregroundStyle(DesignTokens.fg3)
                    .padding(.trailing, 34)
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

    private func removeRecord(_ record: AgentTraceHistoryRecord) {
        _ = AgentTraceHistoryLoader.deleteRecord(runID: record.runID)
        if selectedRunID == record.id {
            selectedRunID = nil
        }
        records.removeAll { $0.id == record.id }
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

private struct AgentHistoryDetailView: View {
    @Environment(\.locale) private var locale

    let record: AgentTraceHistoryRecord
    let latestPrice: Double?
    let onAnalyzeSecurity: (() -> Void)?
    let onDelete: () -> Void

    private var market: Market {
        record.security?.market ?? .sz
    }

    private var comparison: AgentTracePostHocComparison {
        AgentTracePostHocComparison.evaluate(
            snapshotClose: record.snapshotClose,
            latestPrice: latestPrice
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("只读历史快照 · 不发起模型请求")
                    .font(DesignTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg3)
                    .accessibilityIdentifier("agent.history.detail.readonly")

                comparisonCard

                if let diagnosis = record.diagnosis {
                    diagnosisCard(diagnosis)
                }

                if let resultModel = record.resultModel {
                    AgentAnalysisResultCard(model: resultModel, market: market)
                } else {
                    Text("该次分析未生成阶段二结构化详情")
                        .font(DesignTypography.text(.callout, weight: .medium))
                        .foregroundStyle(DesignTokens.fg2)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DesignTokens.panel)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(DesignTokens.line, lineWidth: 1)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityIdentifier("agent.history.detail.no-result")
                }

                if case .referencePlan = record.planSummary {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AgentReferencePlanCopy.planLabel)
                            .font(DesignTypography.text(.callout, weight: .semibold))
                            .foregroundStyle(DesignTokens.amber)
                        Text(AgentReferencePlanCopy.disclaimer)
                            .font(DesignTypography.text(.caption, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let onAnalyzeSecurity {
                    Button(action: onAnalyzeSecurity) {
                        Text("重新进入该标的分析")
                            .font(DesignTypography.text(size: 14, weight: .bold))
                            .foregroundStyle(DesignTokens.accInk)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(DesignTokens.acc)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("agent.history.detail.analyze")
                }

                Button(action: onDelete) {
                    Text("删除此条记录")
                        .font(DesignTypography.text(size: 14, weight: .semibold))
                        .foregroundStyle(DesignTokens.amber)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(DesignTokens.raised)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("agent.history.detail.delete")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(DesignTokens.bg)
        .appDetailChrome(
            title: Text(verbatim: AgentHistoryPresentation.securityHeader(record, locale: locale)),
            subtitle: Text("历史快照详情"),
            identifier: "agent-history-detail"
        )
        .accessibilityIdentifier("agent.history.detail.page")
    }

    private var comparisonCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: AgentHistoryPresentation.planBadge(record.planSummary, locale: locale))
                    .font(DesignTypography.text(.caption, weight: .semibold))
                    .foregroundStyle(DesignTokens.acc)
                Spacer()
                Text(verbatim: AgentHistoryPresentation.timestampText(record.startedAtUTC))
                    .font(DesignTypography.number(.caption, weight: .regular))
                    .foregroundStyle(DesignTokens.fg3)
            }

            HStack(spacing: 12) {
                detailMetric(title: "快照收盘", value: Format.price(comparison.snapshotClose, market: market), color: DesignTokens.fg2)
                detailMetric(title: "最新现价", value: Format.price(comparison.latestPrice, market: market), color: DesignTokens.fg)
                detailMetric(title: "事后涨跌", value: Format.percent(comparison.changePercent), color: UpDownColor.for_(comparison.changePercent))
            }

            AppHairlineDivider()

            HStack(spacing: 12) {
                detailMetric(title: "运行状态", value: AgentHistoryPresentation.statusText(record.terminalStatus, locale: locale), color: DesignTokens.fg2)
                detailMetric(title: "有效K线", value: record.closedBarCount > 0 ? "\(record.closedBarCount)" : "--", color: DesignTokens.fg2)
                detailMetric(title: "数据来源", value: record.providerID.isEmpty ? "--" : record.providerID, color: DesignTokens.fg2)
            }
        }
        .padding(12)
        .background(DesignTokens.panel)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(DesignTokens.line, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.history.detail.comparison")
    }

    private func diagnosisCard(_ model: AgentStage1DiagnosisModel) -> some View {
        let directionColor = AgentStage1DiagnosisPresentation.directionColor(model.direction)
        return VStack(alignment: .leading, spacing: 8) {
            Text("阶段一诊断结果")
                .font(DesignTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)

            Text(verbatim: AgentStage1DiagnosisPresentation.direction(model.direction, locale: locale))
                .font(DesignTypography.text(.title3, weight: .bold))
                .foregroundStyle(directionColor)

            AppHairlineDivider()

            HStack {
                Text("周期")
                    .font(DesignTypography.text(.caption, weight: .regular))
                    .foregroundStyle(DesignTokens.fg2)
                Spacer()
                Text(verbatim: AgentStage1DiagnosisPresentation.cycle(model.cyclePosition, locale: locale))
                    .font(DesignTypography.text(.callout, weight: .medium))
                    .foregroundStyle(DesignTokens.fg)
            }

            if let phase = model.marketPhase {
                HStack {
                    Text("阶段")
                        .font(DesignTypography.text(.caption, weight: .regular))
                        .foregroundStyle(DesignTokens.fg2)
                    Spacer()
                    Text(verbatim: AgentStage1DiagnosisPresentation.phase(phase, locale: locale))
                        .font(DesignTypography.text(.callout, weight: .medium))
                        .foregroundStyle(DesignTokens.fg)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.panel)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(directionColor.opacity(0.45), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: AgentStage1DiagnosisPresentation.accessibilityLabel(model, locale: locale)))
        .accessibilityIdentifier("agent.history.detail.diagnosis")
    }

    private func detailMetric(title: LocalizedStringKey, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DesignTypography.text(.caption2, weight: .regular))
                .foregroundStyle(DesignTokens.fg3)
            Text(verbatim: value)
                .font(DesignTypography.number(.caption, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
