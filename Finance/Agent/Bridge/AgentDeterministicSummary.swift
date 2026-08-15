import Foundation

/// Type-only projection of the frozen Core snapshot. Presentation strings stay in Views.
struct AgentSummaryMetric: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable, Equatable { case currentPrice, ema20, atr14, rangeHigh, rangeLow, closePosition, rangeWidthAtr, distanceToHighAtr, distanceToLowAtr }
    let kind: Kind
    let value: Double?
    var id: Kind { kind }
}

struct AgentFeatureTag: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable, Equatable { case zone, swingStructure, hlCount, barbwire, breakoutEvent }
    enum Semantic: String, Sendable, Equatable { case bullish, bearish, neutral }
    let kind: Kind
    let semantic: Semantic
    let identity: String
    var id: String { identity }
}

struct AgentDeterministicSummary: Equatable, Sendable {
    let metrics: [AgentSummaryMetric]
    let tags: [AgentFeatureTag]

    static func make(snapshot: AnalysisSnapshot) -> AgentDeterministicSummary {
        let frame = snapshot.asKlineFrame()
        let features = MarketFeatures.computeSimpleMarketFeatures(frame, lookback: 40)
        let metrics: [AgentSummaryMetric] = [
            .init(kind: .currentPrice, value: finite(frame.bars.first?.close)), .init(kind: .ema20, value: finite(frame.indicators.ema20.first)), .init(kind: .atr14, value: finite(frame.indicators.atr14.first)),
            .init(kind: .rangeHigh, value: finite(features.rangeHigh)), .init(kind: .rangeLow, value: finite(features.rangeLow)), .init(kind: .closePosition, value: finite(features.pricePosition)),
            .init(kind: .rangeWidthAtr, value: finite(features.rangeWidthAtr)), .init(kind: .distanceToHighAtr, value: finite(features.distToHighAtr)), .init(kind: .distanceToLowAtr, value: finite(features.distToLowAtr)),
        ]
        return AgentDeterministicSummary(metrics: metrics, tags: makeTags(features))
    }

    private static func makeTags(_ f: SimpleMarketFeatures) -> [AgentFeatureTag] {
        var tags = [
            AgentFeatureTag(kind: .zone, semantic: zoneSemantic(f.zone), identity: f.zone),
            AgentFeatureTag(kind: .swingStructure, semantic: .neutral, identity: f.swingStructure),
            AgentFeatureTag(kind: .hlCount, semantic: hlSemantic(f.hlCount), identity: "\(f.hlCount.bullCandidate):\(f.hlCount.bearCandidate)"),
            AgentFeatureTag(kind: .barbwire, semantic: .neutral, identity: f.barbwireCandidate ? "candidate" : "clear"),
        ]
        if f.breakoutEvents.isEmpty { tags.append(AgentFeatureTag(kind: .breakoutEvent, semantic: .neutral, identity: "none")) }
        else { for event in f.breakoutEvents.prefix(4) { tags.append(AgentFeatureTag(kind: .breakoutEvent, semantic: eventSemantic(event.event), identity: "\(event.event):\(event.levelKind)")) } }
        return tags
    }
    private static func zoneSemantic(_ zone: String) -> AgentFeatureTag.Semantic { switch zone { case "upper_third": return .bearish; case "lower_third": return .bullish; default: return .neutral } }
    private static func hlSemantic(_ state: HLCountState) -> AgentFeatureTag.Semantic { if state.bullCandidate != "none" && state.bearCandidate == "none" { return .bullish }; if state.bearCandidate != "none" && state.bullCandidate == "none" { return .bearish }; return .neutral }
    private static func eventSemantic(_ event: String) -> AgentFeatureTag.Semantic { event == "breakout" ? .bullish : (event == "failed" ? .bearish : .neutral) }
    private static func finite(_ value: Double?) -> Double? { value.flatMap { $0.isFinite ? $0 : nil } }
}
