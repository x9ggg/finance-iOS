import Foundation

struct AgentBasisColumn: Equatable, Sendable {
    var id: String
    var title: String
    var minWidth: Double
    var numeric: Bool
}

struct AgentBasisCell: Equatable, Sendable {
    var text: String
    var signedValue: Double?
    var numeric: Bool
}

struct AgentBasisTableModel: Equatable, Sendable {
    var columns: [AgentBasisColumn]
    var rows: [[AgentBasisCell]]
}

struct AgentBasisFactRow: Equatable, Sendable, Identifiable {
    var id: String
    var label: String
    var value: String
    var signedValue: Double?
}

struct AgentBasisTraceNode: Equatable, Sendable, Identifiable {
    var nodeId: String
    var question: String
    var answer: String
    var reason: String
    var barRange: String
    var isProgramFilled: Bool

    var id: String { nodeId + "\u{1e}" + question + "\u{1e}" + answer }
}

struct AgentBasisDisclosureModel: Equatable, Sendable {
    var kline: AgentBasisTableModel
    var geometry: AgentBasisTableModel
    var structure: [AgentBasisFactRow]
    var programNodes: [AgentBasisTraceNode]
    var stage1Trace: [AgentBasisTraceNode]
    var stage2Trace: [AgentBasisTraceNode]
}

enum AgentBasisDisclosure {
    static let geometryColumnIDs = [
        "seq", "barType", "bodyRatio", "upperWickRatio", "lowerWickRatio",
        "closePosition", "rangeAtrRatio", "emaRelation", "overlapPrevRatio",
        "insideSequence", "ioiPattern", "microDouble", "gapBar", "emaGapCount",
        "breakoutPrev", "followThrough12",
    ]

    static func make(snapshot: AnalysisSnapshot, outcome: AnalysisOutcome) -> AgentBasisDisclosureModel {
        let frame = snapshot.asKlineFrame()
        return AgentBasisDisclosureModel(
            kline: klineTable(frame),
            geometry: geometryTable(frame),
            structure: structureRows(MarketFeatures.computeSimpleMarketFeatures(frame)),
            programNodes: DecisionNodes.programGateNodes(frame).compactMap(traceNode(from:)),
            stage1Trace: nodes(from: outcome.stage1, keys: ["gate_trace"]),
            stage2Trace: nodes(from: outcome.stage2, keys: ["decision_trace", "gate_trace"])
        )
    }

    static func signedNumber(_ value: Double, decimals: Int) -> String {
        let body = String(format: "%.\(decimals)f", value)
        return value > 0 ? "+" + body : body
    }

    static func signedPercent(_ value: Double) -> String {
        signedNumber(value, decimals: 2) + "%"
    }

    private static func klineTable(_ frame: KlineFrame) -> AgentBasisTableModel {
        let columns = [
            column("seq", "序号", 36, numeric: true),
            column("time", "时间", 132, numeric: false),
            column("open", "开盘价", 76, numeric: true),
            column("high", "最高价", 76, numeric: true),
            column("low", "最低价", 76, numeric: true),
            column("close", "收盘价", 76, numeric: true),
            column("change", "涨跌幅", 72, numeric: true),
            column("yangYin", "阳阴", 44, numeric: false),
            column("volume", "成交量", 80, numeric: true),
            column("ema20", "EMA20", 80, numeric: true),
            column("atr14", "ATR14", 76, numeric: true),
        ]
        let rows: [[AgentBasisCell]] = frame.bars.enumerated().map { index, bar in
            let ema = index < frame.indicators.ema20.count ? frame.indicators.ema20[index] : Double.nan
            let atr = index < frame.indicators.atr14.count ? frame.indicators.atr14[index] : Double.nan
            let change = bar.close - bar.open
            let percent = bar.open != 0 ? (change / bar.open) * 100 : 0
            let signed = signedPercent(percent)
            return [
                numericCell("\(bar.seq)"),
                textCell(TimeFormat.epochForDisplay(bar.tsOpen, short: true)),
                numericCell(price(bar.open)),
                numericCell(price(bar.high)),
                numericCell(price(bar.low)),
                signedCell(price(bar.close), value: change),
                signedCell(signed, value: percent),
                AgentBasisCell(
                    text: KlineFeatures.barCandleDirectionLabel(bar),
                    signedValue: change,
                    numeric: false
                ),
                numericCell(volume(bar.volume)),
                numericCell(optionalIndicator(ema)),
                numericCell(optionalIndicator(atr)),
            ]
        }
        return AgentBasisTableModel(columns: columns, rows: rows)
    }

    private static func geometryTable(_ frame: KlineFrame) -> AgentBasisTableModel {
        let columns = [
            column("seq", "序号", 36, numeric: true),
            column("barType", "类型", 96, numeric: false),
            column("bodyRatio", "实体比", 64, numeric: true),
            column("upperWickRatio", "上影比", 64, numeric: true),
            column("lowerWickRatio", "下影比", 64, numeric: true),
            column("closePosition", "收盘位置", 72, numeric: true),
            column("rangeAtrRatio", "Range/ATR", 76, numeric: true),
            column("emaRelation", "EMA关系", 64, numeric: false),
            column("overlapPrevRatio", "与前棒重叠", 80, numeric: true),
            column("insideSequence", "ii/iii", 48, numeric: false),
            column("ioiPattern", "ioi", 44, numeric: false),
            column("microDouble", "微双", 48, numeric: false),
            column("gapBar", "缺口", 72, numeric: false),
            column("emaGapCount", "EMA缺口数", 80, numeric: true),
            column("breakoutPrev", "近5突破", 64, numeric: false),
            column("followThrough12", "后续", 56, numeric: false),
        ]
        let rows = KlineFeatures.computeKlineGeometryFeatures(frame).map { feature in
            [
                numericCell("\(feature.seq)"),
                textCell(feature.barType),
                numericCell(KlineFeatures.fmtFeature(feature.bodyRatio)),
                numericCell(KlineFeatures.fmtFeature(feature.upperWickRatio)),
                numericCell(KlineFeatures.fmtFeature(feature.lowerWickRatio)),
                numericCell(KlineFeatures.fmtFeature(feature.closePosition)),
                numericCell(KlineFeatures.fmtFeature(feature.rangeAtrRatio)),
                textCell(feature.emaRelation),
                numericCell(KlineFeatures.fmtFeature(feature.overlapPrevRatio)),
                textCell(feature.insideSequence),
                textCell(feature.ioiPattern ? "True" : "False"),
                textCell(feature.microDouble),
                textCell(feature.gapBar),
                numericCell("\(feature.emaGapCount)"),
                signedCell(feature.breakoutPrev, value: breakoutSign(feature.breakoutPrev)),
                textCell(feature.followThrough12),
            ]
        }
        return AgentBasisTableModel(columns: columns, rows: rows)
    }

    private static func structureRows(_ features: SimpleMarketFeatures) -> [AgentBasisFactRow] {
        var rows: [AgentBasisFactRow] = [
            fact("lookback", "回看棒数", "\(features.lookbackBars)"),
            fact("rangeHigh", "区间高", optionalNumber(features.rangeHigh)),
            fact("rangeLow", "区间低", optionalNumber(features.rangeLow)),
            fact("rangeWidthAtr", "区间宽度", atrMultiple(features.rangeWidthAtr)),
            fact("pricePosition", "收盘分位", optionalFixed(features.pricePosition, decimals: 2)),
            fact("zone", "区间区位", features.zone),
            fact("distHigh", "距上沿 ATR", atrMultiple(features.distToHighAtr)),
            fact("distLow", "距下沿 ATR", atrMultiple(features.distToLowAtr)),
            fact("overlap", "近10棒平均重叠", optionalFixed(features.overlapMean10, decimals: 2)),
            fact("dojiInside", "近10棒十字内包占比", features.dojiInsideRatio10.map { signedPercent($0 * 100) } ?? "N/A"),
            fact("barbwireScore", "铁丝网分数", String(format: "%.2f", features.barbwireScore)),
            fact("barbwire", "铁丝网候选", features.barbwireCandidate ? String(localized: "是") : String(localized: "否")),
            fact("swing", "波段结构", features.swingStructure),
            fact("pivots", "最近枢轴", swingText(features.swings)),
            fact("pullback", "回撤深度", pullbackText(features)),
            fact("breakouts", "突破事件", breakoutText(features.breakoutEvents)),
            fact("hlBull", "多头计数", hlText(count: features.hlCount.bullCount, candidate: features.hlCount.bullCandidate, trigger: features.hlCount.lastBullTriggerSeq), signed: Double(features.hlCount.bullCount)),
            fact("hlBear", "空头计数", hlText(count: features.hlCount.bearCount, candidate: features.hlCount.bearCandidate, trigger: features.hlCount.lastBearTriggerSeq), signed: Double(-features.hlCount.bearCount)),
            fact("supports", "支撑", features.supports.map(price).joined(separator: ", ")),
            fact("resistances", "阻力", features.resistances.map(price).joined(separator: ", ")),
            fact("invalidationLong", "做多失效", optionalNumber(features.invalidationLong)),
            fact("invalidationShort", "做空失效", optionalNumber(features.invalidationShort)),
            fact("measured", "度量运动", measuredText(features.measuredMoves)),
        ]
        rows.removeAll { $0.value.isEmpty }
        return rows
    }

    private static func nodes(from root: JSONValue?, keys: [String]) -> [AgentBasisTraceNode] {
        guard let root else { return [] }
        for key in keys {
            if let rows = root[key].arrayValue {
                let nodes = rows.compactMap(traceNode(from:))
                if !nodes.isEmpty { return nodes }
            }
        }
        return []
    }

    private static func traceNode(from value: JSONValue) -> AgentBasisTraceNode? {
        let nodeId = display(value["node_id"])
        guard !nodeId.isEmpty else { return nil }
        return AgentBasisTraceNode(
            nodeId: nodeId,
            question: display(value["question"]),
            answer: display(value["answer"]),
            reason: display(value["reason"]),
            barRange: display(value["bar_range"]),
            isProgramFilled: value["program_filled"].boolValue ?? false
        )
    }

    private static func column(_ id: String, _ titleKey: String.LocalizationValue, _ minWidth: Double, numeric: Bool) -> AgentBasisColumn {
        AgentBasisColumn(
            id: id,
            title: String(localized: titleKey),
            minWidth: minWidth,
            numeric: numeric
        )
    }

    private static func textCell(_ text: String) -> AgentBasisCell {
        AgentBasisCell(text: text, signedValue: nil, numeric: false)
    }

    private static func numericCell(_ text: String) -> AgentBasisCell {
        AgentBasisCell(text: text, signedValue: nil, numeric: true)
    }

    private static func signedCell(_ text: String, value: Double?) -> AgentBasisCell {
        AgentBasisCell(text: text, signedValue: value, numeric: true)
    }

    private static func fact(_ id: String, _ label: String.LocalizationValue, _ value: String, signed: Double? = nil) -> AgentBasisFactRow {
        AgentBasisFactRow(id: id, label: String(localized: label), value: value, signedValue: signed)
    }

    private static func price(_ value: Double) -> String {
        String(format: "%.4f", value)
    }

    private static func volume(_ value: Double) -> String {
        String(format: "%.0f", value)
    }

    private static func optionalIndicator(_ value: Double) -> String {
        value.isNaN ? "N/A" : String(format: "%.4f", value)
    }

    private static func optionalNumber(_ value: Double?) -> String {
        guard let value else { return "N/A" }
        return price(value)
    }

    private static func optionalFixed(_ value: Double?, decimals: Int) -> String {
        guard let value else { return "N/A" }
        return String(format: "%.\(decimals)f", value)
    }

    private static func atrMultiple(_ value: Double?) -> String {
        guard let value else { return "N/A" }
        return String(format: "%.3f×ATR", value)
    }

    private static func swingText(_ swings: [SwingPivot]) -> String {
        guard !swings.isEmpty else { return "" }
        return swings.prefix(6).map { swing in
            let kind = swing.kind == "high" ? String(localized: "高") : String(localized: "低")
            return "K\(swing.seq)\(kind)\(price(swing.price))"
        }.joined(separator: ", ")
    }

    private static func pullbackText(_ features: SimpleMarketFeatures) -> String {
        guard let depth = features.pullbackDepthAtr else { return "N/A" }
        var text = atrMultiple(depth)
        if let bars = features.pullbackBars, bars != 0 {
            text += String(format: String(localized: "，持续 %lld 棒"), Int64(bars))
        }
        return text
    }

    private static func breakoutText(_ events: [BreakoutEvent]) -> String {
        guard !events.isEmpty else { return String(localized: "无") }
        return events.prefix(4).map { event in
            "\(event.event) \(event.levelKind) \(price(event.levelPrice)) @ K\(event.triggerSeq) (\(event.barRange))"
        }.joined(separator: "; ")
    }

    private static func hlText(count: Int, candidate: String, trigger: Int?) -> String {
        var text = "\(count) (\(candidate))"
        if let trigger {
            text += " K\(trigger)"
        }
        return text
    }

    private static func measuredText(_ moves: [MeasuredMoveCandidate]) -> String {
        guard !moves.isEmpty else { return String(localized: "无") }
        return moves.prefix(4).map { move in
            "\(move.kind) \(price(move.height)) → \(price(move.targetPrice)) (\(move.barRange))"
        }.joined(separator: "; ")
    }

    private static func breakoutSign(_ label: String) -> Double? {
        switch label {
        case "up": return 1
        case "down": return -1
        case "both": return 1
        default: return nil
        }
    }

    private static func display(_ value: JSONValue) -> String {
        if let text = value.stringValue { return text }
        if let number = value.doubleValue {
            if number.isFinite, number == number.rounded(), abs(number) < 1e15 {
                return String(Int(number))
            }
            return String(number)
        }
        if let flag = value.boolValue { return flag ? "true" : "false" }
        if value.isNull { return "" }
        return value.serialized()
    }
}
