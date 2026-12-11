import SwiftUI

struct AgentBasisDisclosureView: View {
    @Environment(\.locale) private var locale

    let model: AgentBasisDisclosureModel
    let contentWidth: CGFloat
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("分析依据")
                    .font(DesignTypography.text(.callout, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Spacer()
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(DesignTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg3)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("agent.basis.disclosure")
            .accessibilityLabel(Text("分析依据"))
            .accessibilityValue(Text(isExpanded ? "已展开" : "已折叠"))
            .accessibilityHint(Text(isExpanded ? "折叠分析依据" : "展开分析依据"))

            if isExpanded {
                tableSection(title: "K 线数据表", identifier: "agent.basis.kline", table: model.kline)
                tableSection(title: "逐棒几何特征表", identifier: "agent.basis.geometry", table: model.geometry)
                structureSection
                traceSection(
                    title: "程序预填节点",
                    identifier: "agent.basis.program-nodes",
                    nodes: model.programNodes,
                    empty: "暂无程序预填节点"
                )
                traceSection(
                    title: "阶段一决策轨迹",
                    identifier: "agent.basis.stage1-trace",
                    nodes: model.stage1Trace,
                    empty: "暂无决策轨迹"
                )
                traceSection(
                    title: "阶段二决策轨迹",
                    identifier: "agent.basis.stage2-trace",
                    nodes: model.stage2Trace,
                    empty: "暂无决策轨迹"
                )
            }
        }
    }

    private func tableSection(title: LocalizedStringKey, identifier: String, table: AgentBasisTableModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
                AgentBasisWideTable(locale: locale, model: table, width: contentWidth, identifier: identifier)
        }
    }

    private var structureSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("结构辅助块")
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
                .padding(.bottom, 6)
            ForEach(Array(model.structure.enumerated()), id: \.element.id) { index, row in
                if index > 0 { AppHairlineDivider() }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: AgentBasisPresentation.factTitle(row.kind, locale: locale))
                        .font(DesignTypography.text(.caption2, weight: .regular))
                        .foregroundStyle(DesignTokens.fg3)
                    Spacer(minLength: 8)
                    Text(verbatim: AgentBasisPresentation.factText(row, locale: locale))
                        .font(DesignTypography.number(.caption2, weight: .medium))
                        .foregroundStyle(signedColor(row.signedValue))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(AgentBasisPresentation.factTitle(row.kind, locale: locale)) \(AgentBasisPresentation.factText(row, locale: locale))"))
            }
        }
        .frame(width: contentWidth > 0 ? contentWidth : nil, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.basis.structure")
        .accessibilityLabel(Text("结构辅助块"))
    }

    private func traceSection(
        title: LocalizedStringKey,
        identifier: String,
        nodes: [AgentBasisTraceNode],
        empty: LocalizedStringKey
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(DesignTypography.text(.caption, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
                .padding(.bottom, 6)
            if nodes.isEmpty {
                Text(empty)
                    .font(DesignTypography.text(.caption2, weight: .regular))
                    .foregroundStyle(DesignTokens.fg3)
                    .padding(.vertical, 5)
            } else {
                ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                    if index > 0 { AppHairlineDivider() }
                    AgentBasisTraceRow(locale: locale, node: node, sectionIdentifier: identifier)
                }
            }
        }
        .frame(width: contentWidth > 0 ? contentWidth : nil, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(Text(title))
    }
}

private struct AgentBasisTraceRow: View {
    let locale: Locale
    let node: AgentBasisTraceNode
    let sectionIdentifier: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(node.isProgramFilled ? "程序" : "模型")
                .font(DesignTypography.text(.caption2, weight: .semibold))
                .foregroundStyle(node.isProgramFilled ? DesignTokens.acc : DesignTokens.fg2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(node.isProgramFilled ? DesignTokens.accSoft : DesignTokens.raised)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.nodeId)
                    .font(DesignTypography.number(.caption2, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                if !node.question.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.question, locale: locale))
                        .font(DesignTypography.text(.caption2, weight: .regular))
                        .foregroundStyle(DesignTokens.fg)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !node.answer.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.answer, locale: locale))
                        .font(DesignTypography.number(.caption2, weight: .medium))
                        .foregroundStyle(DesignTokens.fg)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !node.reason.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.reason, locale: locale))
                        .font(DesignTypography.text(.caption2, weight: .regular))
                        .foregroundStyle(DesignTokens.fg3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !node.barRange.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.barRange, locale: locale))
                        .font(DesignTypography.number(.caption2, weight: .medium))
                        .foregroundStyle(DesignTokens.fg2)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(traceLabel)
        .accessibilityIdentifier("\(sectionIdentifier).node.\(node.nodeId)")
    }

    private var traceLabel: String {
        [
            AgentViewsSemanticLocalizer.localized(node.isProgramFilled ? "程序" : "模型", locale: locale),
            String(format: AgentViewsSemanticLocalizer.localized("节点 %@", locale: locale), locale: locale, node.nodeId),
            node.question.isEmpty ? nil : String(format: AgentViewsSemanticLocalizer.localized("问题 %@", locale: locale), locale: locale, AgentBasisPresentation.humanized(node.question, locale: locale)),
            node.answer.isEmpty ? nil : String(format: AgentViewsSemanticLocalizer.localized("裁定 %@", locale: locale), locale: locale, AgentBasisPresentation.humanized(node.answer, locale: locale)),
            node.reason.isEmpty ? nil : String(format: AgentViewsSemanticLocalizer.localized("依据 %@", locale: locale), locale: locale, AgentBasisPresentation.humanized(node.reason, locale: locale)),
            node.barRange.isEmpty ? nil : String(format: AgentViewsSemanticLocalizer.localized("区间 %@", locale: locale), locale: locale, AgentBasisPresentation.humanized(node.barRange, locale: locale)),
        ].compactMap { $0 }.joined(separator: " ")
    }
}

private struct AgentBasisWideTable: View {
    let locale: Locale
    let model: AgentBasisTableModel
    let width: CGFloat
    let identifier: String

    private var tableWidth: CGFloat {
        let spacing = CGFloat(max(model.columns.count - 1, 0)) * 8
        return CGFloat(model.columns.reduce(0) { $0 + AgentBasisPresentation.columnWidth($1.kind) }) + spacing
    }

    private var viewportHeight: CGFloat {
        let rowHeight: CGFloat = 26
        return min(CGFloat(model.rows.count + 1) * rowHeight, 240)
    }

    var body: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 0) {
                headerRow
                ForEach(Array(model.rows.enumerated()), id: \.offset) { index, row in
                    AppHairlineDivider()
                    dataRow(row, index: index)
                }
            }
            .frame(width: tableWidth, alignment: .leading)
        }
        .frame(width: width > 0 ? width : nil, height: viewportHeight, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            ForEach(model.columns, id: \.id) { column in
                Text(verbatim: AgentBasisPresentation.columnTitle(column.kind, locale: locale))
                    .font(DesignTypography.text(.caption2, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(
                        minWidth: AgentBasisPresentation.columnWidth(column.kind),
                        alignment: AgentBasisPresentation.isNumeric(column.kind) ? .trailing : .leading
                    )
                    .accessibilityIdentifier("\(identifier).col.\(column.id)")
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
    }

    private func dataRow(_ row: [AgentBasisCell], index: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            ForEach(Array(zip(model.columns, row)), id: \.0.id) { column, cell in
                Text(verbatim: AgentBasisPresentation.cellText(cell, column: column.kind, locale: locale))
                    .font(DesignTypography.number(.caption2, weight: .medium))
                    .foregroundStyle(signedColor(cell.signedValue))
                    .frame(
                        minWidth: AgentBasisPresentation.columnWidth(column.kind),
                        alignment: AgentBasisPresentation.isNumeric(column.kind) ? .trailing : .leading
                    )
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel(row))
        .accessibilityIdentifier("\(identifier).row.\(index)")
    }

    private func rowLabel(_ row: [AgentBasisCell]) -> String {
        zip(model.columns, row).map {
            "\(AgentBasisPresentation.columnTitle($0.kind, locale: locale)) \(AgentBasisPresentation.cellText($1, column: $0.kind, locale: locale))"
        }.joined(separator: " ")
    }
}

private func signedColor(_ value: Double?) -> Color {
    guard let value, value != 0 else { return DesignTokens.fg }
    return UpDownColor.for_(value)
}
