import SwiftUI

enum AgentBasisPresentation {
    static func columnTitle(_ kind: AgentBasisColumnKind) -> String {
        switch kind {
        case .sequence: return String(localized: "序号")
        case .time: return String(localized: "时间")
        case .open: return String(localized: "开盘价")
        case .high: return String(localized: "最高价")
        case .low: return String(localized: "最低价")
        case .close: return String(localized: "收盘价")
        case .change: return String(localized: "涨跌幅")
        case .candleDirection: return String(localized: "阳阴")
        case .volume: return String(localized: "成交量")
        case .ema20: return "EMA20"
        case .atr14: return "ATR14"
        case .barType: return String(localized: "类型")
        case .bodyRatio: return String(localized: "实体比")
        case .upperWickRatio: return String(localized: "上影比")
        case .lowerWickRatio: return String(localized: "下影比")
        case .closePosition: return String(localized: "收盘位置")
        case .rangeAtrRatio: return "Range/ATR"
        case .emaRelation: return String(localized: "EMA关系")
        case .overlapPrevious: return String(localized: "与前棒重叠")
        case .insideSequence: return "ii/iii"
        case .ioiPattern: return "ioi"
        case .microDouble: return String(localized: "微双")
        case .gapBar: return String(localized: "缺口")
        case .emaGapCount: return String(localized: "EMA缺口数")
        case .breakoutPrevious: return String(localized: "近5突破")
        case .followThrough: return String(localized: "后续")
        }
    }

    static func factTitle(_ kind: AgentBasisFactKind) -> String {
        switch kind {
        case .lookback: return String(localized: "回看棒数")
        case .rangeHigh: return String(localized: "区间高")
        case .rangeLow: return String(localized: "区间低")
        case .rangeWidthAtr: return String(localized: "区间宽度")
        case .pricePosition: return String(localized: "收盘分位")
        case .zone: return String(localized: "区间区位")
        case .distanceHighAtr: return String(localized: "距上沿 ATR")
        case .distanceLowAtr: return String(localized: "距下沿 ATR")
        case .overlapMean10: return String(localized: "近10棒平均重叠")
        case .dojiInsideRatio10: return String(localized: "近10棒十字内包占比")
        case .barbwireScore: return String(localized: "铁丝网分数")
        case .barbwireCandidate: return String(localized: "铁丝网候选")
        case .swingStructure: return String(localized: "波段结构")
        case .pivots: return String(localized: "最近枢轴")
        case .pullback: return String(localized: "回撤深度")
        case .breakoutEvents: return String(localized: "突破事件")
        case .bullishCount: return String(localized: "多头计数")
        case .bearishCount: return String(localized: "空头计数")
        case .supports: return String(localized: "支撑")
        case .resistances: return String(localized: "阻力")
        case .invalidationLong: return String(localized: "做多失效")
        case .invalidationShort: return String(localized: "做空失效")
        case .measuredMoves: return String(localized: "度量运动")
        }
    }

    static func columnWidth(_ kind: AgentBasisColumnKind) -> Double {
        switch kind {
        case .sequence: return 36
        case .time: return 132
        case .open, .high, .low, .close, .atr14, .rangeAtrRatio: return 76
        case .change, .closePosition: return 72
        case .candleDirection, .ioiPattern: return 44
        case .volume, .ema20, .overlapPrevious, .emaGapCount: return 80
        case .barType: return 112
        case .bodyRatio, .upperWickRatio, .lowerWickRatio, .emaRelation, .breakoutPrevious: return 80
        case .insideSequence, .microDouble, .followThrough: return 72
        case .gapBar: return 96
        }
    }

    static func isNumeric(_ kind: AgentBasisColumnKind) -> Bool {
        switch kind {
        case .time, .candleDirection, .barType, .emaRelation, .insideSequence,
             .ioiPattern, .microDouble, .gapBar, .breakoutPrevious, .followThrough:
            return false
        default:
            return true
        }
    }

    static func cellText(_ cell: AgentBasisCell, column: AgentBasisColumnKind) -> String {
        switch cell.value {
        case .integer(let value): return String(value)
        case .number(let value):
            return column == .volume ? String(format: "%.0f", value) : String(format: "%.4f", value)
        case .optionalNumber(let value):
            guard let value else { return String(localized: "不可用") }
            let decimals = [.bodyRatio, .upperWickRatio, .lowerWickRatio, .closePosition,
                            .rangeAtrRatio, .overlapPrevious].contains(column) ? 3 : 4
            return String(format: "%.*f", decimals, value)
        case .percent(let value): return signed(value * 100, decimals: 2) + "%"
        case .timestamp(let value): return TimeFormat.epochForDisplay(value, short: true)
        case .boolean(let value): return String(localized: value ? "是" : "否")
        case .semantic(let identity): return semanticText(identity)
        default: return String(localized: "不可用")
        }
    }

    static func factText(_ row: AgentBasisFactRow) -> String {
        switch row.value {
        case .integer(let value): return String(value)
        case .number(let value): return String(format: "%.2f", value)
        case .optionalNumber(let value):
            guard let value else { return String(localized: "不可用") }
            switch row.kind {
            case .rangeHigh, .rangeLow, .invalidationLong, .invalidationShort:
                return price(value)
            case .rangeWidthAtr, .distanceHighAtr, .distanceLowAtr:
                return String(format: String(localized: "%.3f×ATR"), value)
            case .pricePosition, .overlapMean10:
                return String(format: "%.2f", value)
            default:
                return String(format: "%.3f", value)
            }
        case .percent(let value): return String(format: "%.0f%%", value * 100)
        case .boolean(let value): return String(localized: value ? "是" : "否")
        case .semantic(let identity): return semanticText(identity)
        case .swings(let values):
            return values.isEmpty ? String(localized: "无") : values.map {
                String(format: String(localized: "K%lld %@ %@"), Int64($0.sequence), semanticText($0.kind), price($0.price))
            }.joined(separator: String(localized: "，"))
        case .pullback(let depth, let bars):
            guard let depth else { return String(localized: "不可用") }
            let base = String(format: String(localized: "%.3f×ATR"), depth)
            guard let bars, bars != 0 else { return base }
            return base + String(format: String(localized: "，持续 %lld 棒"), Int64(bars))
        case .breakouts(let values):
            return values.isEmpty ? String(localized: "无") : values.map {
                String(
                    format: String(localized: "%@ %@ %@，第 %lld 棒，区间 %@"),
                    semanticText($0.event), semanticText($0.level), price($0.price),
                    Int64($0.triggerSequence), humanized($0.barRange)
                )
            }.joined(separator: String(localized: "；"))
        case .count(let value):
            let base = String(
                format: String(localized: "%lld，候选 %@"),
                Int64(value.count), semanticText(value.candidate)
            )
            guard let trigger = value.triggerSequence else { return base }
            return base + String(format: String(localized: "，最近触发第 %lld 棒"), Int64(trigger))
        case .prices(let values):
            return values.isEmpty ? String(localized: "无") : values.map(price).joined(separator: String(localized: "，"))
        case .measuredMoves(let values):
            return values.isEmpty ? String(localized: "无") : values.map {
                String(
                    format: String(localized: "%@，高度 %@，目标 %@，区间 %@"),
                    semanticText($0.kind), price($0.height), price($0.targetPrice), humanized($0.barRange)
                )
            }.joined(separator: String(localized: "；"))
        case .timestamp:
            return String(localized: "不可用")
        }
    }

    static func semanticText(_ identity: AgentBasisSemanticIdentity) -> String {
        let code = identity.machineCode
        switch identity.domain {
        case .candleDirection:
            return ["bull": String(localized: "阳线"), "bear": String(localized: "阴线"), "flat": String(localized: "平盘")][code]
                ?? String(localized: "未知")
        case .barType:
            let copy = [
                "inside": String(localized: "内包棒"), "outside_bull": String(localized: "多头外包棒"),
                "outside_bear": String(localized: "空头外包棒"), "flat": String(localized: "平价棒"),
                "doji": String(localized: "十字星"), "trend_bull": String(localized: "多头趋势棒"),
                "trend_bear": String(localized: "空头趋势棒"), "other": String(localized: "其他棒型"),
            ]
            return copy[code] ?? String(localized: "未知")
        case .emaRelation:
            return ["above": String(localized: "位于 EMA 上方"), "below": String(localized: "位于 EMA 下方"),
                    "touch": String(localized: "触及 EMA"), "unknown": String(localized: "未知")][code]
                ?? String(localized: "未知")
        case .insideSequence:
            return ["none": String(localized: "无"), "ii": String(localized: "双内包"),
                    "iii": String(localized: "三内包")][code] ?? String(localized: "未知")
        case .microDouble:
            return ["none": String(localized: "无"), "MDB": String(localized: "微型双底"),
                    "MDT": String(localized: "微型双顶")][code] ?? String(localized: "未知")
        case .gap:
            return ["none": String(localized: "无"), "bull_gap": String(localized: "多头 EMA 缺口"),
                    "bear_gap": String(localized: "空头 EMA 缺口")][code] ?? String(localized: "未知")
        case .breakoutDirection:
            return ["none": String(localized: "无突破"), "up": String(localized: "向上突破"),
                    "down": String(localized: "向下突破"), "both": String(localized: "双向突破")][code]
                ?? String(localized: "未知")
        case .followThrough:
            return ["pending": String(localized: "待确认"), "yes": String(localized: "延续"),
                    "no": String(localized: "未延续"), "failed": String(localized: "延续失败")][code]
                ?? String(localized: "未知")
        case .zone:
            return ["upper_third": String(localized: "区间上部"), "middle_third": String(localized: "区间中部"),
                    "lower_third": String(localized: "区间下部"), "unknown": String(localized: "未知")][code]
                ?? String(localized: "未知")
        case .swingStructure:
            return ["HH+HL": String(localized: "更高高点与更高低点"), "LL+LH": String(localized: "更低低点与更低高点"),
                    "mixed": String(localized: "混合结构"), "insufficient": String(localized: "样本不足")][code]
                ?? String(localized: "未知")
        case .pivotKind:
            return ["high": String(localized: "高点"), "low": String(localized: "低点")][code]
                ?? String(localized: "未知")
        case .breakoutEvent:
            return ["breakout": String(localized: "突破"), "failed": String(localized: "突破失败"),
                    "test": String(localized: "回测")][code] ?? String(localized: "未知")
        case .breakoutLevel:
            return ["range_high": String(localized: "区间上沿"), "range_low": String(localized: "区间下沿")][code]
                ?? String(localized: "未知价位")
        case .hlCandidate:
            return ["none": String(localized: "无候选"), "h1": String(localized: "一级多头回调"),
                    "h2": String(localized: "二级多头回调"), "h3": String(localized: "三级多头回调"),
                    "l1": String(localized: "一级空头回调"), "l2": String(localized: "二级空头回调"),
                    "l3": String(localized: "三级空头回调")][code] ?? String(localized: "未知")
        case .measuredMove:
            return ["range_up": String(localized: "区间向上投影"), "range_down": String(localized: "区间向下投影"),
                    "leg_up": String(localized: "波段向上投影"), "leg_down": String(localized: "波段向下投影")][code]
                ?? String(localized: "未知")
        }
    }

    static func humanized(_ text: String) -> String {
        let replacements: [(String, String)] = [
            ("outside_bull", semanticText(.init(domain: .barType, machineCode: "outside_bull"))),
            ("outside_bear", semanticText(.init(domain: .barType, machineCode: "outside_bear"))),
            ("trend_bull", semanticText(.init(domain: .barType, machineCode: "trend_bull"))),
            ("trend_bear", semanticText(.init(domain: .barType, machineCode: "trend_bear"))),
            ("upper_third", semanticText(.init(domain: .zone, machineCode: "upper_third"))),
            ("middle_third", semanticText(.init(domain: .zone, machineCode: "middle_third"))),
            ("lower_third", semanticText(.init(domain: .zone, machineCode: "lower_third"))),
            ("normal_channel", String(localized: "正常通道")),
            ("micro_channel", String(localized: "微型通道")),
            ("tight_channel", String(localized: "窄通道")),
            ("broad_channel", String(localized: "宽通道")),
            ("trending_tr", String(localized: "趋势型震荡")),
            ("trading_range", String(localized: "震荡区间")),
            ("extreme_tr", String(localized: "极端震荡")),
            ("bull_gap", semanticText(.init(domain: .gap, machineCode: "bull_gap"))),
            ("bear_gap", semanticText(.init(domain: .gap, machineCode: "bear_gap"))),
            ("range_high", semanticText(.init(domain: .breakoutLevel, machineCode: "range_high"))),
            ("range_low", semanticText(.init(domain: .breakoutLevel, machineCode: "range_low"))),
            ("range_up", semanticText(.init(domain: .measuredMove, machineCode: "range_up"))),
            ("range_down", semanticText(.init(domain: .measuredMove, machineCode: "range_down"))),
            ("leg_up", semanticText(.init(domain: .measuredMove, machineCode: "leg_up"))),
            ("leg_down", semanticText(.init(domain: .measuredMove, machineCode: "leg_down"))),
            ("bullish", String(localized: "多头")),
            ("bearish", String(localized: "空头")),
            ("neutral", String(localized: "中性")),
            ("transitioning", String(localized: "转换中")),
            ("trending", String(localized: "趋势中")),
            ("stable", String(localized: "稳定")),
        ]
        let rendered = replacements.reduce(text) {
            $0.replacingOccurrences(of: $1.0, with: $1.1)
        }
        return rendered.replacingOccurrences(
            of: #"\b[A-Za-z][A-Za-z0-9]*(?:_[A-Za-z0-9]+)+\b"#,
            with: String(localized: "内部状态"),
            options: .regularExpression
        )
    }

    private static func price(_ value: Double) -> String { String(format: "%.4f", value) }

    private static func signed(_ value: Double, decimals: Int) -> String {
        let body = String(format: "%.*f", decimals, value)
        return value > 0 ? "+" + body : body
    }
}

struct AgentBasisDisclosureView: View {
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
            AgentBasisWideTable(model: table, width: contentWidth, identifier: identifier)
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
                    Text(verbatim: AgentBasisPresentation.factTitle(row.kind))
                        .font(DesignTypography.text(.caption2, weight: .regular))
                        .foregroundStyle(DesignTokens.fg3)
                    Spacer(minLength: 8)
                    Text(verbatim: AgentBasisPresentation.factText(row))
                        .font(DesignTypography.number(.caption2, weight: .medium))
                        .foregroundStyle(signedColor(row.signedValue))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(AgentBasisPresentation.factTitle(row.kind)) \(AgentBasisPresentation.factText(row))"))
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
                    AgentBasisTraceRow(node: node, sectionIdentifier: identifier)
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
                    Text(verbatim: AgentBasisPresentation.humanized(node.question))
                        .font(DesignTypography.text(.caption2, weight: .regular))
                        .foregroundStyle(DesignTokens.fg)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !node.answer.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.answer))
                        .font(DesignTypography.number(.caption2, weight: .medium))
                        .foregroundStyle(DesignTokens.fg)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !node.reason.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.reason))
                        .font(DesignTypography.text(.caption2, weight: .regular))
                        .foregroundStyle(DesignTokens.fg3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !node.barRange.isEmpty {
                    Text(verbatim: AgentBasisPresentation.humanized(node.barRange))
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
            node.isProgramFilled ? String(localized: "程序") : String(localized: "模型"),
            String(format: String(localized: "节点 %@"), node.nodeId),
            node.question.isEmpty ? nil : String(format: String(localized: "问题 %@"), AgentBasisPresentation.humanized(node.question)),
            node.answer.isEmpty ? nil : String(format: String(localized: "裁定 %@"), AgentBasisPresentation.humanized(node.answer)),
            node.reason.isEmpty ? nil : String(format: String(localized: "依据 %@"), AgentBasisPresentation.humanized(node.reason)),
            node.barRange.isEmpty ? nil : String(format: String(localized: "区间 %@"), AgentBasisPresentation.humanized(node.barRange)),
        ].compactMap { $0 }.joined(separator: " ")
    }
}

private struct AgentBasisWideTable: View {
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
                Text(verbatim: AgentBasisPresentation.columnTitle(column.kind))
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
                Text(verbatim: AgentBasisPresentation.cellText(cell, column: column.kind))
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
            "\(AgentBasisPresentation.columnTitle($0.kind)) \(AgentBasisPresentation.cellText($1, column: $0.kind))"
        }.joined(separator: " ")
    }
}

private func signedColor(_ value: Double?) -> Color {
    guard let value, value != 0 else { return DesignTokens.fg }
    return UpDownColor.for_(value)
}
