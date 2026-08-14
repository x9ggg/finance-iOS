import Foundation
import XCTest
@testable import Finance

final class FinanceAgentDeterministicSummaryTests: XCTestCase {
    func testSummaryHasNineStableMappingsAndUsesAtMostFortyBars() throws {
        let snapshot = makeSnapshot(count: 45)
        let summary = AgentDeterministicSummary.make(snapshot: snapshot)

        XCTAssertEqual(summary.metrics.map(\.kind), [
            .currentPrice, .ema20, .atr14,
            .rangeHigh, .rangeLow, .closePosition,
            .rangeWidthAtr, .distanceToHighAtr, .distanceToLowAtr,
        ])
        XCTAssertEqual(summary.features.lookbackBars, 40)
        XCTAssertEqual(summary.metrics.first?.value, snapshot.closedBars.first?.close)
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
        XCTAssertTrue(tags.contains { $0.source == "zone" })
        XCTAssertTrue(tags.contains { $0.source == "swing_structure" })
        XCTAssertTrue(tags.contains { $0.source == "hl_count" })
        XCTAssertTrue(tags.contains { $0.source == "barbwire" })
        XCTAssertTrue(tags.contains { $0.source == "breakout_events" })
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
}
