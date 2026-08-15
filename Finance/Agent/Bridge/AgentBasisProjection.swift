import Foundation

enum AgentBasisColumnKind: String, CaseIterable, Equatable, Sendable {
    case sequence = "seq"
    case time, open, high, low, close, change
    case candleDirection = "yangYin"
    case volume, ema20, atr14
    case barType, bodyRatio, upperWickRatio, lowerWickRatio, closePosition, rangeAtrRatio
    case emaRelation
    case overlapPrevious = "overlapPrevRatio"
    case insideSequence, ioiPattern, microDouble, gapBar, emaGapCount
    case breakoutPrevious = "breakoutPrev"
    case followThrough = "followThrough12"
}

enum AgentBasisFactKind: String, CaseIterable, Equatable, Sendable {
    case lookback, rangeHigh, rangeLow, rangeWidthAtr, pricePosition, zone
    case distanceHighAtr, distanceLowAtr, overlapMean10, dojiInsideRatio10
    case barbwireScore, barbwireCandidate, swingStructure, pivots, pullback
    case breakoutEvents, bullishCount, bearishCount, supports, resistances
    case invalidationLong, invalidationShort, measuredMoves
}

enum AgentBasisSemanticDomain: String, Equatable, Sendable {
    case candleDirection
    case barType
    case emaRelation
    case insideSequence
    case microDouble
    case gap
    case breakoutDirection
    case followThrough
    case zone
    case swingStructure
    case pivotKind
    case breakoutEvent
    case breakoutLevel
    case hlCandidate
    case measuredMove
}

/// A typed domain plus an audit-only code. The View maps recognized codes to
/// human semantics and uses an "unknown" label for new codes; it never renders
/// `machineCode` as user-facing text.
struct AgentBasisSemanticIdentity: Equatable, Sendable {
    var domain: AgentBasisSemanticDomain
    var machineCode: String
}

struct AgentBasisSwingValue: Equatable, Sendable {
    var sequence: Int
    var kind: AgentBasisSemanticIdentity
    var price: Double
}

struct AgentBasisBreakoutValue: Equatable, Sendable {
    var event: AgentBasisSemanticIdentity
    var level: AgentBasisSemanticIdentity
    var price: Double
    var triggerSequence: Int
    var barRange: String
}

struct AgentBasisCountValue: Equatable, Sendable {
    var count: Int
    var candidate: AgentBasisSemanticIdentity
    var triggerSequence: Int?
}

struct AgentBasisMeasuredMoveValue: Equatable, Sendable {
    var kind: AgentBasisSemanticIdentity
    var height: Double
    var targetPrice: Double
    var barRange: String
}

enum AgentBasisValue: Equatable, Sendable {
    case integer(Int)
    case number(Double)
    case optionalNumber(Double?)
    case percent(Double)
    case timestamp(Double)
    case boolean(Bool)
    case semantic(AgentBasisSemanticIdentity)
    case swings([AgentBasisSwingValue])
    case pullback(depthAtr: Double?, bars: Int?)
    case breakouts([AgentBasisBreakoutValue])
    case count(AgentBasisCountValue)
    case prices([Double])
    case measuredMoves([AgentBasisMeasuredMoveValue])
}

struct AgentBasisColumn: Equatable, Sendable, Identifiable {
    var kind: AgentBasisColumnKind
    var id: String { kind.rawValue }
}

struct AgentBasisCell: Equatable, Sendable {
    var value: AgentBasisValue
    /// Numeric sign used by the app's gain/loss color convention.
    var signedValue: Double?
}

struct AgentBasisTableModel: Equatable, Sendable {
    var columns: [AgentBasisColumn]
    var rows: [[AgentBasisCell]]
}

struct AgentBasisFactRow: Equatable, Sendable, Identifiable {
    var kind: AgentBasisFactKind
    var value: AgentBasisValue
    var signedValue: Double?
    var id: String { kind.rawValue }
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

/// Produces typed evidence data only. The corresponding View adapter owns all
/// titles, localization, formatting, sizing, colors and accessibility copy.
enum AgentBasisProjection {
    static let geometryColumnKinds: [AgentBasisColumnKind] = [
        .sequence, .barType, .bodyRatio, .upperWickRatio, .lowerWickRatio,
        .closePosition, .rangeAtrRatio, .emaRelation, .overlapPrevious,
        .insideSequence, .ioiPattern, .microDouble, .gapBar, .emaGapCount,
        .breakoutPrevious, .followThrough,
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

    private static func klineTable(_ frame: KlineFrame) -> AgentBasisTableModel {
        let kinds: [AgentBasisColumnKind] = [
            .sequence, .time, .open, .high, .low, .close, .change,
            .candleDirection, .volume, .ema20, .atr14,
        ]
        let rows = frame.bars.enumerated().map { index, bar in
            let ema = index < frame.indicators.ema20.count ? frame.indicators.ema20[index] : .nan
            let atr = index < frame.indicators.atr14.count ? frame.indicators.atr14[index] : .nan
            let change = bar.close - bar.open
            let percent = bar.open == 0 ? 0 : change / bar.open
            let direction = change > 0 ? "bull" : (change < 0 ? "bear" : "flat")
            return [
                cell(.integer(bar.seq)),
                cell(.timestamp(bar.tsOpen)),
                cell(.number(bar.open)), cell(.number(bar.high)), cell(.number(bar.low)),
                cell(.number(bar.close), signed: change),
                cell(.percent(percent), signed: percent),
                cell(.semantic(identity(.candleDirection, direction)), signed: change),
                cell(.number(bar.volume)),
                cell(.optionalNumber(ema.isNaN ? nil : ema)),
                cell(.optionalNumber(atr.isNaN ? nil : atr)),
            ]
        }
        return AgentBasisTableModel(columns: kinds.map(AgentBasisColumn.init), rows: rows)
    }

    private static func geometryTable(_ frame: KlineFrame) -> AgentBasisTableModel {
        let rows = KlineFeatures.computeKlineGeometryFeatures(frame).map { feature in
            [
                cell(.integer(feature.seq)),
                cell(.semantic(identity(.barType, feature.barType))),
                cell(.optionalNumber(feature.bodyRatio)),
                cell(.optionalNumber(feature.upperWickRatio)),
                cell(.optionalNumber(feature.lowerWickRatio)),
                cell(.optionalNumber(feature.closePosition)),
                cell(.optionalNumber(feature.rangeAtrRatio)),
                cell(.semantic(identity(.emaRelation, feature.emaRelation))),
                cell(.optionalNumber(feature.overlapPrevRatio)),
                cell(.semantic(identity(.insideSequence, feature.insideSequence))),
                cell(.boolean(feature.ioiPattern)),
                cell(.semantic(identity(.microDouble, feature.microDouble))),
                cell(.semantic(identity(.gap, feature.gapBar))),
                cell(.integer(feature.emaGapCount)),
                cell(
                    .semantic(identity(.breakoutDirection, feature.breakoutPrev)),
                    signed: breakoutSign(feature.breakoutPrev)
                ),
                cell(.semantic(identity(.followThrough, feature.followThrough12))),
            ]
        }
        return AgentBasisTableModel(columns: geometryColumnKinds.map(AgentBasisColumn.init), rows: rows)
    }

    private static func structureRows(_ features: SimpleMarketFeatures) -> [AgentBasisFactRow] {
        let swings = features.swings.prefix(6).map {
            AgentBasisSwingValue(sequence: $0.seq, kind: identity(.pivotKind, $0.kind), price: $0.price)
        }
        let breakouts = features.breakoutEvents.prefix(4).map {
            AgentBasisBreakoutValue(
                event: identity(.breakoutEvent, $0.event),
                level: identity(.breakoutLevel, $0.levelKind),
                price: $0.levelPrice,
                triggerSequence: $0.triggerSeq,
                barRange: $0.barRange
            )
        }
        let measured = features.measuredMoves.prefix(4).map {
            AgentBasisMeasuredMoveValue(
                kind: identity(.measuredMove, $0.kind),
                height: $0.height,
                targetPrice: $0.targetPrice,
                barRange: $0.barRange
            )
        }
        return [
            fact(.lookback, .integer(features.lookbackBars)),
            fact(.rangeHigh, .optionalNumber(features.rangeHigh)),
            fact(.rangeLow, .optionalNumber(features.rangeLow)),
            fact(.rangeWidthAtr, .optionalNumber(features.rangeWidthAtr)),
            fact(.pricePosition, .optionalNumber(features.pricePosition)),
            fact(.zone, .semantic(identity(.zone, features.zone))),
            fact(.distanceHighAtr, .optionalNumber(features.distToHighAtr)),
            fact(.distanceLowAtr, .optionalNumber(features.distToLowAtr)),
            fact(.overlapMean10, .optionalNumber(features.overlapMean10)),
            fact(.dojiInsideRatio10, features.dojiInsideRatio10.map { .percent($0) } ?? .optionalNumber(nil)),
            fact(.barbwireScore, .number(features.barbwireScore)),
            fact(.barbwireCandidate, .boolean(features.barbwireCandidate)),
            fact(.swingStructure, .semantic(identity(.swingStructure, features.swingStructure))),
            fact(.pivots, .swings(swings)),
            fact(.pullback, .pullback(depthAtr: features.pullbackDepthAtr, bars: features.pullbackBars)),
            fact(.breakoutEvents, .breakouts(breakouts)),
            fact(
                .bullishCount,
                .count(AgentBasisCountValue(
                    count: features.hlCount.bullCount,
                    candidate: identity(.hlCandidate, features.hlCount.bullCandidate),
                    triggerSequence: features.hlCount.lastBullTriggerSeq
                )),
                signed: Double(features.hlCount.bullCount)
            ),
            fact(
                .bearishCount,
                .count(AgentBasisCountValue(
                    count: features.hlCount.bearCount,
                    candidate: identity(.hlCandidate, features.hlCount.bearCandidate),
                    triggerSequence: features.hlCount.lastBearTriggerSeq
                )),
                signed: Double(-features.hlCount.bearCount)
            ),
            fact(.supports, .prices(features.supports)),
            fact(.resistances, .prices(features.resistances)),
            fact(.invalidationLong, .optionalNumber(features.invalidationLong)),
            fact(.invalidationShort, .optionalNumber(features.invalidationShort)),
            fact(.measuredMoves, .measuredMoves(measured)),
        ]
    }

    private static func nodes(from root: JSONValue?, keys: [String]) -> [AgentBasisTraceNode] {
        guard let root else { return [] }
        for key in keys {
            if let rows = root[key].arrayValue {
                let result = rows.compactMap(traceNode(from:))
                if !result.isEmpty { return result }
            }
        }
        return []
    }

    private static func traceNode(from value: JSONValue) -> AgentBasisTraceNode? {
        let nodeId = auditText(value["node_id"])
        guard !nodeId.isEmpty else { return nil }
        return AgentBasisTraceNode(
            nodeId: nodeId,
            question: auditText(value["question"]),
            answer: auditText(value["answer"]),
            reason: auditText(value["reason"]),
            barRange: auditText(value["bar_range"]),
            isProgramFilled: value["program_filled"].boolValue ?? false
        )
    }

    private static func identity(_ domain: AgentBasisSemanticDomain, _ code: String) -> AgentBasisSemanticIdentity {
        AgentBasisSemanticIdentity(domain: domain, machineCode: code)
    }

    private static func cell(_ value: AgentBasisValue, signed: Double? = nil) -> AgentBasisCell {
        AgentBasisCell(value: value, signedValue: signed)
    }

    private static func fact(
        _ kind: AgentBasisFactKind,
        _ value: AgentBasisValue,
        signed: Double? = nil
    ) -> AgentBasisFactRow {
        AgentBasisFactRow(kind: kind, value: value, signedValue: signed)
    }

    private static func breakoutSign(_ code: String) -> Double? {
        switch code {
        case "up", "both": return 1
        case "down": return -1
        default: return nil
        }
    }

    private static func auditText(_ value: JSONValue) -> String {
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
