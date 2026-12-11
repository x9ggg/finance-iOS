import Foundation
import XCTest
@testable import Finance

final class FinanceAgentDeterministicSummaryTests: XCTestCase {
    func testSummaryHasNineStableMappingsAndUsesAtMostFortyBars() throws {
        let snapshot = makeSnapshot(count: 45)
        let summary = AgentDeterministicSummary.make(snapshot: snapshot)
        let sameNewestForty = makeSnapshot(bars: Array(snapshot.closedBars.prefix(40)))
        let fortyBarSummary = AgentDeterministicSummary.make(snapshot: sameNewestForty)

        XCTAssertEqual(summary.metrics.map(\.kind), [
            .currentPrice, .ema20, .atr14,
            .rangeHigh, .rangeLow, .closePosition,
            .rangeWidthAtr, .distanceToHighAtr, .distanceToLowAtr,
        ])
        XCTAssertEqual(summary.metrics.count, 9)
        XCTAssertEqual(summary.metrics.first?.value, snapshot.closedBars.first?.close)
        XCTAssertEqual(summary.metrics, fortyBarSummary.metrics)
        XCTAssertEqual(summary.tags, fortyBarSummary.tags)
    }

    func testWarmupIndicatorsAreUnavailableRatherThanZero() {
        let summary = AgentDeterministicSummary.make(snapshot: makeSnapshot(count: 10))
        XCTAssertNil(summary.metrics.first { $0.kind == .ema20 }?.value)
        XCTAssertNil(summary.metrics.first { $0.kind == .atr14 }?.value)
        XCTAssertNotEqual(summary.metrics.first { $0.kind == .ema20 }?.value, 0)
        XCTAssertNotEqual(summary.metrics.first { $0.kind == .atr14 }?.value, 0)
    }

    func testTagsExposeOnlyExistingFeatureSources() {
        let tags = AgentDeterministicSummary.make(snapshot: makeSnapshot(count: 40)).tags
        XCTAssertTrue(tags.contains { $0.kind == .zone })
        XCTAssertTrue(tags.contains { $0.kind == .swingStructure })
        XCTAssertTrue(tags.contains { $0.kind == .hlCount })
        XCTAssertTrue(tags.contains { $0.kind == .barbwire })
        XCTAssertTrue(tags.contains { $0.kind == .breakoutEvent })
    }

    func testTagIdentityUsesClosedHLCandidateAndBreakoutLevelTypes() {
        let high = AgentFeatureTag(
            kind: .hlCount,
            semantic: .bullish,
            identity: .hl(high: .h2, low: .none)
        )
        let lowBreakout = AgentFeatureTag(
            kind: .breakoutEvent,
            semantic: .bearish,
            identity: .breakout(event: .failed, level: .rangeLow)
        )

        XCTAssertEqual(high.identity, .hl(high: .h2, low: .none))
        XCTAssertEqual(high.id, "hl-h2-none")
        XCTAssertEqual(lowBreakout.identity, .breakout(event: .failed, level: .rangeLow))
        XCTAssertEqual(lowBreakout.id, "breakout-failed-range_low")
    }

    func testHLSummaryAccessibilityLocalizesNoneAndUnknownWithoutRawTokens() {
        let noneLabel = AgentFeatureTagPresentation.hlAccessibilityLabel(high: .none, low: .none)
        let unknownLabel = AgentFeatureTagPresentation.hlAccessibilityLabel(high: .unknown, low: .unknown)

        XCTAssertTrue(noneLabel.contains(AgentViewsSemanticLocalizer.localized("无")))
        XCTAssertTrue(unknownLabel.contains(AgentViewsSemanticLocalizer.localized("未知")))
        XCTAssertFalse(noneLabel.contains("NONE"))
        XCTAssertFalse(unknownLabel.contains("UNKNOWN"))
    }

    func testTagSemanticsMapToGainLossAndNeutralColorRoles() {
        XCTAssertEqual(AgentFeatureTagPresentation.colorRole(for: .bullish), .gain)
        XCTAssertEqual(AgentFeatureTagPresentation.colorRole(for: .bearish), .loss)
        XCTAssertEqual(AgentFeatureTagPresentation.colorRole(for: .neutral), .neutral)
    }

    func testTagColorsFollowConfiguredGainLossConvention() {
        XCTAssertEqual(
            AgentFeatureTagPresentation.configuredColorRole(
                for: .bullish,
                convention: .redUpGreenDown
            ),
            .red
        )
        XCTAssertEqual(
            AgentFeatureTagPresentation.configuredColorRole(
                for: .bearish,
                convention: .redUpGreenDown
            ),
            .green
        )
        XCTAssertEqual(
            AgentFeatureTagPresentation.configuredColorRole(
                for: .bullish,
                convention: .greenUpRedDown
            ),
            .green
        )
        XCTAssertEqual(
            AgentFeatureTagPresentation.configuredColorRole(
                for: .bearish,
                convention: .greenUpRedDown
            ),
            .red
        )
        XCTAssertEqual(
            AgentFeatureTagPresentation.configuredColorRole(
                for: .neutral,
                convention: .greenUpRedDown
            ),
            .neutral
        )
    }

    func testUnknownHLCandidatesStayNeutralAndRecognizedCandidatesCarryDirection() {
        var features = controlledFeatures(swing: "mixed", events: [])
        features.hlCount = HLCountState(
            bullCount: 0, bearCount: 0, lastBullTriggerSeq: nil,
            lastBearTriggerSeq: nil, bullCandidate: "untrusted-h4",
            bearCandidate: "untrusted-l9", barRange: "K1-K40"
        )
        var tag = try! XCTUnwrap(AgentDeterministicSummary.makeTags(features).first { $0.kind == .hlCount })
        XCTAssertEqual(tag.semantic, .neutral)
        XCTAssertEqual(AgentFeatureTagPresentation.colorRole(for: tag.semantic), .neutral)
        features.hlCount.bullCandidate = "h3"
        features.hlCount.bearCandidate = "none"
        tag = try! XCTUnwrap(AgentDeterministicSummary.makeTags(features).first { $0.kind == .hlCount })
        XCTAssertEqual(tag.semantic, .bullish)
        XCTAssertEqual(AgentFeatureTagPresentation.colorRole(for: tag.semantic), .gain)
    }

    func testActualFeatureProjectionCombinesSwingEventAndLevelSemantics() {
        var features = controlledFeatures(
            swing: "HH+HL",
            events: [
                breakout(event: "breakout", level: "range_high"),
                breakout(event: "breakout", level: "range_low"),
                breakout(event: "failed", level: "range_high"),
                breakout(event: "failed", level: "range_low"),
            ]
        )

        var tags = AgentDeterministicSummary.makeTags(features)
        XCTAssertEqual(tags.first { $0.kind == .swingStructure }?.semantic, .bullish)
        XCTAssertEqual(
            tags.filter { $0.kind == .breakoutEvent }.map(\.semantic),
            [.bullish, .bearish, .bearish, .bullish]
        )
        XCTAssertEqual(
            tags.filter { $0.kind == .breakoutEvent }.map {
                AgentFeatureTagPresentation.colorRole(for: $0.semantic)
            },
            [.gain, .loss, .loss, .gain]
        )

        features.swingStructure = "LL+LH"
        features.breakoutEvents = [
            breakout(event: "test", level: "range_high"),
            breakout(event: "test", level: "range_low"),
            breakout(event: "unknown", level: "range_high"),
        ]
        tags = AgentDeterministicSummary.makeTags(features)
        XCTAssertEqual(tags.first { $0.kind == .swingStructure }?.semantic, .bearish)
        XCTAssertEqual(
            tags.filter { $0.kind == .breakoutEvent }.map(\.semantic),
            [.bullish, .bearish, .neutral]
        )

        for range in ["mixed", "insufficient", "unknown"] {
            features.swingStructure = range
            let swing = AgentDeterministicSummary.makeTags(features)
                .first { $0.kind == .swingStructure }
            XCTAssertEqual(swing?.semantic, .neutral)
            XCTAssertEqual(swing.map { AgentFeatureTagPresentation.colorRole(for: $0.semantic) }, .neutral)
        }
    }

    private func makeSnapshot(count: Int) -> AnalysisSnapshot {
        let bars = (0..<count).map { index in
            let close = 100.0 + Double(count - index) * 0.2
            return KlineBar(
                seq: index + 1,
                tsOpen: Double(1_700_000_000 - index * 86_400) * 1_000,
                open: close - 0.1,
                high: close + 0.4,
                low: close - 0.4,
                close: close,
                volume: 1_000,
                closed: true
            )
        }
        return makeSnapshot(bars: bars)
    }

    private func makeSnapshot(bars: [KlineBar]) -> AnalysisSnapshot {
        let instrument = MarketInstrument(providerID: "fixture", exchangeOrVenue: "SSE", sourceSymbol: "600000")
        let series = MarketSeries(
            instrument: instrument,
            timeframe: "1D",
            session: MarketSessionDefaults.sessionRules(forExchange: "SSE"),
            priceAdjustmentPolicy: .forwardAdjusted,
            derivation: nil
        )
        let provenance = SnapshotProvenance.from(
            series: series,
            trustTier: .official,
            requestTimeUTC: Date(timeIntervalSince1970: 1_700_000_000)
        )
        return AnalysisSnapshot(
            series: series,
            closedBars: bars,
            provenance: provenance,
            k1OpenTimeUTCMs: bars[0].tsOpen
        )
    }

    private func breakout(event: String, level: String) -> BreakoutEvent {
        BreakoutEvent(
            levelPrice: 100,
            levelKind: level,
            event: event,
            triggerSeq: 1,
            barRange: "K1",
            note: "controlled fixture"
        )
    }

    private func controlledFeatures(
        swing: String,
        events: [BreakoutEvent]
    ) -> SimpleMarketFeatures {
        SimpleMarketFeatures(
            lookbackBars: 40,
            rangeHigh: 110,
            rangeLow: 90,
            rangeWidthAtr: 4,
            pricePosition: 0.5,
            zone: "middle_third",
            distToHighAtr: 2,
            distToLowAtr: 2,
            overlapMean10: 0.5,
            dojiInsideRatio10: 0.2,
            barbwireScore: 0.1,
            barbwireCandidate: false,
            swingStructure: swing,
            swings: [],
            pullbackDepthAtr: nil,
            pullbackBars: nil,
            breakoutEvents: events,
            hlCount: HLCountState(
                bullCount: 0,
                bearCount: 0,
                lastBullTriggerSeq: nil,
                lastBearTriggerSeq: nil,
                bullCandidate: "none",
                bearCandidate: "none",
                barRange: "K1-K40"
            ),
            supports: [],
            resistances: [],
            invalidationLong: nil,
            invalidationShort: nil,
            measuredMoves: []
        )
    }
}
