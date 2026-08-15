import SwiftUI

/// Shared View-layer semantic localizer. Both the compact summary and the
/// expanded analysis-basis tables consume the same machine-code mappings so a
/// zone/event/level can never drift between the two presentations.
private final class AgentViewsSemanticLocalizerBundleToken: NSObject {}

enum AgentViewsSemanticLocalizer {
    private static let localizationBundle: Bundle = {
        let tokenBundle = Bundle(for: AgentViewsSemanticLocalizerBundleToken.self)
        if tokenBundle.path(forResource: "Localizable", ofType: "strings", inDirectory: "en.lproj") != nil {
            return tokenBundle
        }
        return Bundle.allBundles.first {
            $0.path(forResource: "Localizable", ofType: "strings", inDirectory: "en.lproj") != nil
        } ?? tokenBundle
    }()

    static func localized(_ key: String, locale: Locale = .current) -> String {
        let identifiers = [locale.identifier, locale.language.languageCode?.identifier]
            .compactMap { $0 }
        for identifier in identifiers {
            guard let path = localizationBundle.path(forResource: identifier, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { continue }
            let value = bundle.localizedString(forKey: key, value: nil, table: "Localizable")
            if value != key { return value }
        }
        return key
    }

    static func marketDisplayName(_ market: Market, locale: Locale = .current) -> String {
        localized(market.displayName, locale: locale)
    }

    static func zone(_ code: String, locale: Locale = .current) -> String {
        switch code {
        case "upper_third": return localized("区间上部", locale: locale)
        case "middle_third": return localized("区间中部", locale: locale)
        case "lower_third": return localized("区间下部", locale: locale)
        default: return localized("未知", locale: locale)
        }
    }

    static func event(_ code: String, locale: Locale = .current) -> String {
        switch code {
        case "breakout": return localized("突破", locale: locale)
        case "test": return localized("回测", locale: locale)
        case "failed": return localized("突破失败", locale: locale)
        case "none": return localized("无", locale: locale)
        default: return localized("未知", locale: locale)
        }
    }

    static func level(_ code: String?, locale: Locale = .current) -> String {
        switch code {
        case "range_high": return localized("区间上沿", locale: locale)
        case "range_low": return localized("区间下沿", locale: locale)
        case "unknown": return localized("未知价位", locale: locale)
        default: return ""
        }
    }
}

enum AgentBasisPresentation {
    static func columnTitle(_ kind: AgentBasisColumnKind, locale: Locale = .current) -> String {
        let l = { AgentViewsSemanticLocalizer.localized($0, locale: locale) }
        switch kind {
        case .sequence: return l("序号")
        case .time: return l("时间")
        case .open: return l("开盘价")
        case .high: return l("最高价")
        case .low: return l("最低价")
        case .close: return l("收盘价")
        case .change: return l("涨跌幅")
        case .candleDirection: return l("阳阴")
        case .volume: return l("成交量")
        case .ema20: return "EMA20"
        case .atr14: return "ATR14"
        case .barType: return l("类型")
        case .bodyRatio: return l("实体比")
        case .upperWickRatio: return l("上影比")
        case .lowerWickRatio: return l("下影比")
        case .closePosition: return l("收盘位置")
        case .rangeAtrRatio: return "Range/ATR"
        case .emaRelation: return l("EMA关系")
        case .overlapPrevious: return l("与前棒重叠")
        case .insideSequence: return "ii/iii"
        case .ioiPattern: return "ioi"
        case .microDouble: return l("微双")
        case .gapBar: return l("缺口")
        case .emaGapCount: return l("EMA缺口数")
        case .breakoutPrevious: return l("近5突破")
        case .followThrough: return l("后续")
        }
    }

    static func factTitle(_ kind: AgentBasisFactKind, locale: Locale = .current) -> String {
        let l = { AgentViewsSemanticLocalizer.localized($0, locale: locale) }
        switch kind {
        case .lookback: return l("回看棒数")
        case .rangeHigh: return l("区间高")
        case .rangeLow: return l("区间低")
        case .rangeWidthAtr: return l("区间宽度")
        case .pricePosition: return l("收盘分位")
        case .zone: return l("区间区位")
        case .distanceHighAtr: return l("距上沿 ATR")
        case .distanceLowAtr: return l("距下沿 ATR")
        case .overlapMean10: return l("近10棒平均重叠")
        case .dojiInsideRatio10: return l("近10棒十字内包占比")
        case .barbwireScore: return l("铁丝网分数")
        case .barbwireCandidate: return l("铁丝网候选")
        case .swingStructure: return l("波段结构")
        case .pivots: return l("最近枢轴")
        case .pullback: return l("回撤深度")
        case .breakoutEvents: return l("突破事件")
        case .bullishCount: return l("多头计数")
        case .bearishCount: return l("空头计数")
        case .supports: return l("支撑")
        case .resistances: return l("阻力")
        case .invalidationLong: return l("做多失效")
        case .invalidationShort: return l("做空失效")
        case .measuredMoves: return l("度量运动")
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

    static func cellText(_ cell: AgentBasisCell, column: AgentBasisColumnKind, locale: Locale = .current) -> String {
        let l = { AgentViewsSemanticLocalizer.localized($0, locale: locale) }
        switch cell.value {
        case .integer(let value): return String(value)
        case .number(let value):
            return column == .volume
                ? String(format: "%.0f", locale: locale, value)
                : String(format: "%.4f", locale: locale, value)
        case .optionalNumber(let value):
            guard let value else { return l("不可用") }
            let decimals = [.bodyRatio, .upperWickRatio, .lowerWickRatio, .closePosition,
                            .rangeAtrRatio, .overlapPrevious].contains(column) ? 3 : 4
            return String(format: "%.*f", locale: locale, decimals, value)
        case .percent(let value): return signed(value * 100, decimals: 2, locale: locale) + "%"
        case .timestamp(let value): return TimeFormat.epochForDisplay(value, short: true)
        case .boolean(let value): return l(value ? "是" : "否")
        case .semantic(let identity): return semanticText(identity, locale: locale)
        default: return l("不可用")
        }
    }

    static func factText(_ row: AgentBasisFactRow, locale: Locale = .current) -> String {
        let l = { AgentViewsSemanticLocalizer.localized($0, locale: locale) }
        switch row.value {
        case .integer(let value): return String(value)
        case .number(let value): return String(format: "%.2f", locale: locale, value)
        case .optionalNumber(let value):
            guard let value else { return l("不可用") }
            switch row.kind {
            case .rangeHigh, .rangeLow, .invalidationLong, .invalidationShort:
                return price(value, locale: locale)
            case .rangeWidthAtr, .distanceHighAtr, .distanceLowAtr:
                return String(format: l("%.3f×ATR"), locale: locale, value)
            case .pricePosition, .overlapMean10:
                return String(format: "%.2f", locale: locale, value)
            default:
                return String(format: "%.3f", locale: locale, value)
            }
        case .percent(let value): return String(format: "%.0f%%", locale: locale, value * 100)
        case .boolean(let value): return l(value ? "是" : "否")
        case .semantic(let identity): return semanticText(identity, locale: locale)
        case .swings(let values):
            return values.isEmpty ? l("无") : values.map {
                String(format: l("K%lld %@ %@"), locale: locale, Int64($0.sequence), semanticText($0.kind, locale: locale), price($0.price, locale: locale))
            }.joined(separator: l("，"))
        case .pullback(let depth, let bars):
            guard let depth else { return l("不可用") }
            let base = String(format: l("%.3f×ATR"), locale: locale, depth)
            guard let bars, bars != 0 else { return base }
            return base + String(format: l("，持续 %lld 棒"), locale: locale, Int64(bars))
        case .breakouts(let values):
            return values.isEmpty ? l("无") : values.map {
                String(
                    format: l("%@ %@ %@，第 %lld 棒，区间 %@"), locale: locale,
                    semanticText($0.event, locale: locale), semanticText($0.level, locale: locale), price($0.price, locale: locale),
                    Int64($0.triggerSequence), humanized($0.barRange, locale: locale)
                )
            }.joined(separator: l("；"))
        case .count(let value):
            let base = String(
                format: l("%lld，候选 %@"), locale: locale,
                Int64(value.count), semanticText(value.candidate, locale: locale)
            )
            guard let trigger = value.triggerSequence else { return base }
            return base + String(format: l("，最近触发第 %lld 棒"), locale: locale, Int64(trigger))
        case .prices(let values):
            return values.isEmpty ? l("无") : values.map { price($0, locale: locale) }.joined(separator: l("，"))
        case .measuredMoves(let values):
            return values.isEmpty ? l("无") : values.map {
                String(
                    format: l("%@，高度 %@，目标 %@，区间 %@"), locale: locale,
                    semanticText($0.kind, locale: locale), price($0.height, locale: locale), price($0.targetPrice, locale: locale), humanized($0.barRange, locale: locale)
                )
            }.joined(separator: l("；"))
        case .timestamp:
            return l("不可用")
        }
    }

    static func semanticText(_ identity: AgentBasisSemanticIdentity) -> String {
        semanticText(identity, locale: .current)
    }

    static func semanticText(_ identity: AgentBasisSemanticIdentity, locale: Locale) -> String {
        let l = { AgentViewsSemanticLocalizer.localized($0, locale: locale) }
        let code = identity.machineCode
        switch identity.domain {
        case .candleDirection:
            return ["bull": l("阳线"), "bear": l("阴线"), "flat": l("平盘")][code] ?? l("未知")
        case .barType:
            let copy = [
                "inside": l("内包棒"), "outside_bull": l("多头外包棒"),
                "outside_bear": l("空头外包棒"), "flat": l("平价棒"),
                "doji": l("十字星"), "trend_bull": l("多头趋势棒"),
                "trend_bear": l("空头趋势棒"), "other": l("其他棒型"),
            ]
            return copy[code] ?? l("未知")
        case .emaRelation:
            return ["above": l("位于 EMA 上方"), "below": l("位于 EMA 下方"),
                    "touch": l("触及 EMA"), "unknown": l("未知")][code] ?? l("未知")
        case .insideSequence:
            return ["none": l("无"), "ii": l("双内包"), "iii": l("三内包")][code] ?? l("未知")
        case .microDouble:
            return ["none": l("无"), "MDB": l("微型双底"), "MDT": l("微型双顶")][code] ?? l("未知")
        case .gap:
            return ["none": l("无"), "bull_gap": l("多头 EMA 缺口"), "bear_gap": l("空头 EMA 缺口")][code] ?? l("未知")
        case .breakoutDirection:
            return ["none": l("无突破"), "up": l("向上突破"),
                    "down": l("向下突破"), "both": l("双向突破")][code] ?? l("未知")
        case .followThrough:
            return ["pending": l("待确认"), "yes": l("延续"),
                    "no": l("未延续"), "failed": l("延续失败")][code] ?? l("未知")
        case .zone:
            return AgentViewsSemanticLocalizer.zone(code, locale: locale)
        case .swingStructure:
            return ["HH+HL": l("更高高点与更高低点"), "LL+LH": l("更低低点与更低高点"),
                    "mixed": l("混合结构"), "insufficient": l("样本不足")][code] ?? l("未知")
        case .pivotKind:
            return ["high": l("高点"), "low": l("低点")][code] ?? l("未知")
        case .breakoutEvent:
            return AgentViewsSemanticLocalizer.event(code, locale: locale)
        case .breakoutLevel:
            let value = AgentViewsSemanticLocalizer.level(code, locale: locale)
            return value.isEmpty ? l("未知价位") : value
        case .hlCandidate:
            return ["none": l("无候选"), "h1": l("一级多头回调"),
                    "h2": l("二级多头回调"), "h3": l("三级多头回调"),
                    "l1": l("一级空头回调"), "l2": l("二级空头回调"),
                    "l3": l("三级空头回调")][code] ?? l("未知")
        case .measuredMove:
            return ["range_up": l("区间向上投影"), "range_down": l("区间向下投影"),
                    "leg_up": l("波段向上投影"), "leg_down": l("波段向下投影")][code] ?? l("未知")
        }
    }

    static func humanized(_ text: String, locale: Locale = .current) -> String {
        let l = { AgentViewsSemanticLocalizer.localized($0, locale: locale) }
        let replacements: [(String, String)] = [
            ("outside_bull", semanticText(.init(domain: .barType, machineCode: "outside_bull"), locale: locale)),
            ("outside_bear", semanticText(.init(domain: .barType, machineCode: "outside_bear"), locale: locale)),
            ("trend_bull", semanticText(.init(domain: .barType, machineCode: "trend_bull"), locale: locale)),
            ("trend_bear", semanticText(.init(domain: .barType, machineCode: "trend_bear"), locale: locale)),
            ("upper_third", AgentViewsSemanticLocalizer.zone("upper_third", locale: locale)),
            ("middle_third", AgentViewsSemanticLocalizer.zone("middle_third", locale: locale)),
            ("lower_third", AgentViewsSemanticLocalizer.zone("lower_third", locale: locale)),
            ("normal_channel", l("正常通道")), ("micro_channel", l("微型通道")),
            ("tight_channel", l("窄通道")), ("broad_channel", l("宽通道")),
            ("trending_tr", l("趋势型震荡")), ("trading_range", l("震荡区间")),
            ("extreme_tr", l("极端震荡")),
            ("bull_gap", semanticText(.init(domain: .gap, machineCode: "bull_gap"), locale: locale)),
            ("bear_gap", semanticText(.init(domain: .gap, machineCode: "bear_gap"), locale: locale)),
            ("range_high", AgentViewsSemanticLocalizer.level("range_high", locale: locale)),
            ("range_low", AgentViewsSemanticLocalizer.level("range_low", locale: locale)),
            ("range_up", semanticText(.init(domain: .measuredMove, machineCode: "range_up"), locale: locale)),
            ("range_down", semanticText(.init(domain: .measuredMove, machineCode: "range_down"), locale: locale)),
            ("leg_up", semanticText(.init(domain: .measuredMove, machineCode: "leg_up"), locale: locale)),
            ("leg_down", semanticText(.init(domain: .measuredMove, machineCode: "leg_down"), locale: locale)),
            ("bullish", l("多头")), ("bearish", l("空头")), ("neutral", l("中性")),
            ("transitioning", l("转换中")), ("trending", l("趋势中")), ("stable", l("稳定")),
        ]
        let rendered = replacements.reduce(text) {
            $0.replacingOccurrences(of: $1.0, with: $1.1)
        }
        return rendered.replacingOccurrences(
            of: #"\b[A-Za-z][A-Za-z0-9]*(?:_[A-Za-z0-9]+)+\b"#,
            with: l("内部状态"),
            options: .regularExpression
        )
    }

    private static func price(_ value: Double, locale: Locale = .current) -> String {
        String(format: "%.4f", locale: locale, value)
    }

    private static func signed(_ value: Double, decimals: Int, locale: Locale = .current) -> String {
        let body = String(format: "%.*f", locale: locale, decimals, value)
        return value > 0 ? "+" + body : body
    }
}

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
