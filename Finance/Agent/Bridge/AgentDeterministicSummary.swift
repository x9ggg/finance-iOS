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
    enum Identity: Equatable, Sendable {
        enum Zone: String, Sendable { case upperThird = "upper_third", middleThird = "middle_third", lowerThird = "lower_third", unknown }
        enum Swing: String, Sendable {
            case higherHighHigherLow = "HH+HL"
            case lowerLowLowerHigh = "LL+LH"
            case mixed
            case insufficient
            case unknown
        }
        enum HighCount: String, Sendable { case none, h1, h2, h3, unknown }
        enum LowCount: String, Sendable { case none, l1, l2, l3, unknown }
        enum Barbwire: String, Sendable { case candidate, clear }
        enum Event: String, Sendable { case breakout, test, failed, none, unknown }
        enum BreakoutLevel: String, Sendable { case rangeHigh = "range_high", rangeLow = "range_low", unknown }
        case zone(Zone)
        case swing(Swing)
        case hl(high: HighCount, low: LowCount)
        case barbwire(Barbwire)
        case breakout(event: Event, level: BreakoutLevel?)
    }
    let kind: Kind
    let semantic: Semantic
    let identity: Identity
    var id: String {
        switch identity {
        case .zone(let value): return "zone-\(value.rawValue)"
        case .swing(let value): return "swing-\(value.rawValue)"
        case .hl(let high, let low): return "hl-\(high.rawValue)-\(low.rawValue)"
        case .barbwire(let value): return "barbwire-\(value.rawValue)"
        case .breakout(let event, let level): return "breakout-\(event.rawValue)-\(level?.rawValue ?? "none")"
        }
    }
}

struct AgentDeterministicSummary: Equatable, Sendable {
    let metrics: [AgentSummaryMetric]
    let tags: [AgentFeatureTag]

    static func make(snapshot: AnalysisSnapshot) -> AgentDeterministicSummary {
        let bars = Array(snapshot.closedBars.prefix(AgentBasisCaliber.structureWindowBars))
        let summarySnapshot = AnalysisSnapshot(
            series: snapshot.series,
            closedBars: bars,
            provenance: snapshot.provenance,
            k1OpenTimeUTCMs: bars.first?.tsOpen ?? snapshot.k1OpenTimeUTCMs
        )
        let frame = summarySnapshot.asKlineFrame()
        let features = AgentBasisCaliber.structureFeatures(for: frame)
        let metrics: [AgentSummaryMetric] = [
            .init(kind: .currentPrice, value: finite(frame.bars.first?.close)), .init(kind: .ema20, value: finite(frame.indicators.ema20.first)), .init(kind: .atr14, value: finite(frame.indicators.atr14.first)),
            .init(kind: .rangeHigh, value: finite(features.rangeHigh)), .init(kind: .rangeLow, value: finite(features.rangeLow)), .init(kind: .closePosition, value: finite(features.pricePosition)),
            .init(kind: .rangeWidthAtr, value: finite(features.rangeWidthAtr)), .init(kind: .distanceToHighAtr, value: finite(features.distToHighAtr)), .init(kind: .distanceToLowAtr, value: finite(features.distToLowAtr)),
        ]
        return AgentDeterministicSummary(metrics: metrics, tags: makeTags(features))
    }

    static func makeTags(_ f: SimpleMarketFeatures) -> [AgentFeatureTag] {
        var tags = [
            AgentFeatureTag(kind: .zone, semantic: zoneSemantic(f.zone), identity: .zone(zoneIdentity(f.zone))),
            AgentFeatureTag(kind: .swingStructure, semantic: swingSemantic(f.swingStructure), identity: .swing(swingIdentity(f.swingStructure))),
            AgentFeatureTag(
                kind: .hlCount,
                semantic: hlSemantic(f.hlCount),
                identity: .hl(
                    high: highCountIdentity(f.hlCount.bullCandidate),
                    low: lowCountIdentity(f.hlCount.bearCandidate)
                )
            ),
            AgentFeatureTag(kind: .barbwire, semantic: .neutral, identity: .barbwire(f.barbwireCandidate ? .candidate : .clear)),
        ]
        if f.breakoutEvents.isEmpty { tags.append(AgentFeatureTag(kind: .breakoutEvent, semantic: .neutral, identity: .breakout(event: .none, level: nil))) }
        else {
            for event in f.breakoutEvents.prefix(4) {
                tags.append(AgentFeatureTag(
                    kind: .breakoutEvent,
                    semantic: eventSemantic(event.event, levelKind: event.levelKind),
                    identity: .breakout(
                        event: eventIdentity(event.event),
                        level: breakoutLevelIdentity(event.levelKind)
                    )
                ))
            }
        }
        return tags
    }
    private static func zoneIdentity(_ value: String) -> AgentFeatureTag.Identity.Zone { AgentFeatureTag.Identity.Zone(rawValue: value) ?? .unknown }
    private static func swingIdentity(_ value: String) -> AgentFeatureTag.Identity.Swing { AgentFeatureTag.Identity.Swing(rawValue: value) ?? .unknown }
    private static func highCountIdentity(_ value: String) -> AgentFeatureTag.Identity.HighCount { AgentFeatureTag.Identity.HighCount(rawValue: value) ?? .unknown }
    private static func lowCountIdentity(_ value: String) -> AgentFeatureTag.Identity.LowCount { AgentFeatureTag.Identity.LowCount(rawValue: value) ?? .unknown }
    private static func eventIdentity(_ value: String) -> AgentFeatureTag.Identity.Event { AgentFeatureTag.Identity.Event(rawValue: value) ?? .unknown }
    private static func breakoutLevelIdentity(_ value: String) -> AgentFeatureTag.Identity.BreakoutLevel { AgentFeatureTag.Identity.BreakoutLevel(rawValue: value) ?? .unknown }
    private static func zoneSemantic(_ zone: String) -> AgentFeatureTag.Semantic { switch zone { case "upper_third": return .bearish; case "lower_third": return .bullish; default: return .neutral } }
    private static func swingSemantic(_ swing: String) -> AgentFeatureTag.Semantic { switch swing { case "HH+HL": return .bullish; case "LL+LH": return .bearish; default: return .neutral } }
    /// Only the six typed H/L candidates carry direction.  In particular, an
    /// unknown token is not evidence of a candidate merely because it is a
    /// non-empty string (Core output is deliberately treated as untrusted at
    /// this presentation boundary).
    private static func hlSemantic(_ state: HLCountState) -> AgentFeatureTag.Semantic {
        let bullish = Set(["h1", "h2", "h3"])
        let bearish = Set(["l1", "l2", "l3"])
        let isBullish = bullish.contains(state.bullCandidate)
        let isBearish = bearish.contains(state.bearCandidate)
        if isBullish && !isBearish { return .bullish }
        if isBearish && !isBullish { return .bearish }
        return .neutral
    }
    private static func eventSemantic(_ event: String, levelKind: String) -> AgentFeatureTag.Semantic {
        switch (event, levelKind) {
        case ("breakout", "range_high"), ("test", "range_high"), ("failed", "range_low"):
            return .bullish
        case ("breakout", "range_low"), ("test", "range_low"), ("failed", "range_high"):
            return .bearish
        default:
            return .neutral
        }
    }
    private static func finite(_ value: Double?) -> Double? { value.flatMap { $0.isFinite ? $0 : nil } }
}
