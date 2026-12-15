import XCTest
import os
@testable import Finance

final class FinanceAgentKlineQualityContractTests: XCTestCase {
    private let shanghai = SecurityID(market: .sh, code: "600000")
    private let shenzhen = SecurityID(market: .sz, code: "000001")
    private let hongKong = SecurityID(market: .hk, code: "00700")
    private let unitedStates = SecurityID(market: .us, code: "AAPL")
    private let calendar = CompositeTradingCalendar()

    // MARK: - Quality issue codes

    func testEmptyBarsAreTechnicalFailure() throws {
        let outcome = evaluate(security: shanghai, bars: [], now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(outcome.issueCodes, [.emptyBars])
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("empty_bars"))
        XCTAssertTrue(outcome.diagnostics.isBlocking(.emptyBars))
        XCTAssertFalse(outcome.diagnostics.continuedFromAvailableData)
        guard case .failed(.noUsableBars(let message, _, _, _)) = outcome else {
            return XCTFail("empty bars must be a technical failure, got \(outcome)")
        }
        XCTAssertTrue(message.contains("没有可用 K 线"))
    }

    func testNineteenClosedBarsAreNonBlockingAndSkipModel() throws {
        let window = try closedWindow(for: shanghai, closedCount: 19)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        let snapshot = try eligible(outcome)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("insufficient_closed_bars"))
        XCTAssertFalse(outcome.diagnostics.isBlocking(.insufficientClosedBars))
        XCTAssertEqual(outcome.diagnostics.closedBarCount, 19)
        XCTAssertEqual(snapshot.closedBars.count, 19)
        XCTAssertFalse(outcome.diagnostics.entersModelStages)
        XCTAssertTrue(outcome.diagnostics.continuedFromAvailableData)
        XCTAssertTrue(outcome.diagnostics.continuationExplanation.contains("已基于现有数据继续分析"))
    }

    func testZeroClosedBarsAfterSanitizeAreTechnicalFailure() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let bars = [
            repoBar(date: date, open: .nan, high: .nan, low: .nan, close: .nan),
        ]
        let outcome = evaluate(security: shanghai, bars: bars, now: date.addingTimeInterval(86_400))
        XCTAssertEqual(outcome.diagnostics.closedBarCount, 0)
        XCTAssertTrue(outcome.issueCodes.contains(.nonFiniteOHLC) || outcome.issueCodes.contains(.emptyBars))
        guard case .failed(.noUsableBars) = outcome else {
            return XCTFail("zero usable bars must fail, got \(outcome)")
        }
    }

    func testOutOfOrderTimestampsAreNormalizedAndRemainDiagnostic() throws {
        var window = try closedWindow(for: shanghai)
        let last = window.bars.removeLast()
        let previous = window.bars.removeLast()
        window.bars.append(last)
        window.bars.append(previous)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        let snapshot = try eligible(outcome)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("out_of_order_timestamps"))
        XCTAssertTrue(outcome.diagnostics.issues.contains { $0.code == .outOfOrderTimestamps && $0.message.contains("乱序") })
        XCTAssertFalse(outcome.diagnostics.isBlocking(.outOfOrderTimestamps))
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertEqual(snapshot.closedBars.map(\.tsOpen), snapshot.closedBars.map(\.tsOpen).sorted(by: >))
        XCTAssertEqual(Set(snapshot.closedBars.map { Int64($0.tsOpen) }).count, snapshot.closedBars.count)
    }

    func testDuplicateTimestampsAreDeterministicallyDeduplicatedAndRemainDiagnostic() throws {
        var window = try closedWindow(for: shanghai)
        let last = window.bars[window.bars.count - 1]
        window.bars[window.bars.count - 2] = repoBar(date: last.date, open: 11, high: 12, low: 10, close: 11.5)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        let snapshot = try eligible(outcome)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("duplicate_timestamps"))
        XCTAssertTrue(outcome.diagnostics.issues.contains { $0.code == .duplicateTimestamps && $0.message.contains("重复") })
        XCTAssertFalse(outcome.diagnostics.isBlocking(.duplicateTimestamps))
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount - 1)
        XCTAssertEqual(try XCTUnwrap(snapshot.closedBars.first?.close), last.close, accuracy: 0.0001)
        XCTAssertEqual(Set(snapshot.closedBars.map { Int64($0.tsOpen) }).count, snapshot.closedBars.count)
    }

    func testNonFiniteOHLCRemainsDiagnosticWhenUsableBarsRemain() throws {
        var window = try closedWindow(for: shanghai)
        let last = window.bars.removeLast()
        window.bars.append(repoBar(date: last.date, open: last.open, high: last.high, low: last.low, close: .nan))
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("non_finite_ohlc"))
        let snapshot = try eligible(outcome)
        XCTAssertGreaterThanOrEqual(snapshot.closedBars.count, AgentKlineQualityDiagnostics.minimumModelClosedBarCount)
        XCTAssertFalse(outcome.diagnostics.isBlocking(.nonFiniteOHLC))
        XCTAssertTrue(outcome.diagnostics.entersModelStages)
    }

    func testInfiniteCloseRemainsDiagnosticAfterSanitize() throws {
        var window = try closedWindow(for: shanghai)
        let last = window.bars.removeLast()
        window.bars.append(repoBar(date: last.date, open: last.open, high: last.high, low: last.low, close: .infinity))
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("non_finite_ohlc"))
        XCTAssertEqual(outcome.mapping.rawNonFiniteOHLC, true)
        let sanitized = try XCTUnwrap(outcome.mapping.bars.first)
        XCTAssertTrue(sanitized.close.isFinite)
        XCTAssertFalse(outcome.diagnostics.isBlocking(.nonFiniteOHLC))
        let snapshot = try eligible(outcome)
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertTrue(snapshot.closedBars.allSatisfy { bar in
            [bar.open, bar.high, bar.low, bar.close].allSatisfy(\.isFinite)
        })
    }

    func testRawHighBelowLowRemainsDiagnosticAfterSanitize() throws {
        var window = try closedWindow(for: shanghai)
        let last = window.bars.removeLast()
        // Open/close sit inside the swapped range, so Core `normalized()` would hide high < low.
        window.bars.append(repoBar(date: last.date, open: 10.2, high: 9.5, low: 11.0, close: 10.4))
        XCTAssertLessThan(window.bars.last!.high, window.bars.last!.low)
        XCTAssertGreaterThanOrEqual(window.bars.last!.normalizedCompatibleHigh, window.bars.last!.normalizedCompatibleLow)

        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("invalid_ohlc_consistency"))
        XCTAssertFalse(outcome.diagnostics.isBlocking(.invalidOHLCConsistency))
        XCTAssertEqual(try eligible(outcome).closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)

        let unsanitized = KlineBar(
            seq: 1,
            tsOpen: last.date.timeIntervalSince1970 * 1_000,
            open: 10.2,
            high: 9.5,
            low: 11.0,
            close: 10.4,
            volume: 1_000,
            closed: true
        )
        XCTAssertTrue(
            DataQualityGate.validateOHLC([unsanitized]).contains { $0.code == .invalidOHLCConsistency }
        )
    }

    func testHaltLikeContinuityGapIsDiagnosticAndContinues() throws {
        var window = try closedWindow(for: shanghai, closedCount: RepositoryKlineMapping.requiredClosedBarCount + 1)
        window.bars.remove(at: window.bars.count - 8)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        let snapshot = try eligible(outcome)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("continuity_gap"))
        XCTAssertFalse(outcome.diagnostics.isBlocking(.continuityGap))
        XCTAssertGreaterThanOrEqual(snapshot.closedBars.count, AgentKlineQualityDiagnostics.minimumModelClosedBarCount)
        XCTAssertTrue(outcome.diagnostics.entersModelStages)
        XCTAssertTrue(outcome.diagnostics.continuationExplanation.contains("已基于现有数据继续分析"))
    }

    func testShortWindowBetween20And119ContinuesWithCountDiagnostic() throws {
        let window = try closedWindow(for: shanghai, closedCount: 40)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        let snapshot = try eligible(outcome)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("insufficient_closed_bars"))
        XCTAssertFalse(outcome.diagnostics.isBlocking(.insufficientClosedBars))
        XCTAssertEqual(outcome.diagnostics.closedBarCount, 40)
        XCTAssertEqual(snapshot.closedBars.count, 40)
        XCTAssertTrue(outcome.diagnostics.entersModelStages)
        XCTAssertTrue(outcome.diagnostics.continuedFromAvailableData)
    }

    func testStaleDataIsDiagnosticNotHardStop() throws {
        let window = try closedWindow(for: shanghai)
        let staleNow = window.now.addingTimeInterval(20 * 86_400)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: staleNow)
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("stale_data"))
        XCTAssertFalse(outcome.diagnostics.isBlocking(.staleData))
        XCTAssertEqual(try eligible(outcome).closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertTrue(outcome.diagnostics.entersModelStages)
    }

    func testUnknownCalendarOnBridgeIsDiagnosticNotHardStop() throws {
        let window = try closedWindow(for: shanghai)
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: shanghai,
            dataSourceKind: .automatic,
            repositoryName: "contract-repository",
            repositoryCacheIdentity: "contract-repository"
        ).get()
        let outcome = RepositoryKlineQualityPipeline.evaluate(
            bars: window.bars,
            security: shanghai,
            fetch: facts,
            now: window.now,
            calendar: UnknownSessionCalendar()
        )
        XCTAssertTrue(outcome.issueCodes.map(\.rawValue).contains("unknown_calendar_cannot_assert_freshness"))
        XCTAssertFalse(outcome.diagnostics.isBlocking(.unknownCalendarCannotAssertFreshness))
        XCTAssertEqual(try eligible(outcome).closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertTrue(outcome.diagnostics.entersModelStages)
    }

    func testUnknownCalendarCannotAssertFreshness() throws {
        let window = try closedWindow(for: shanghai)
        let series = makeMarketSeries(
            providerID: "unknown-calendar",
            exchangeOrVenue: "NO_SUCH_VENUE",
            sourceSymbol: "ZZZZ",
            timeframe: RepositoryKlineMapping.timeframe
        )
        XCTAssertEqual(series.session.sessionKey, "unknown")
        let mapping = RepositoryKlineMapping.mapBars(window.bars, market: shanghai.market, now: window.now)
        let result = DataQualityGate.evaluate(
            barsRaw: mapping.bars,
            series: series,
            trustTier: .unofficial,
            requiredClosedBarCount: RepositoryKlineMapping.requiredClosedBarCount,
            now: window.now,
            calendar: calendar
        )
        guard case .ineligible(let noPlan) = result else {
            return XCTFail("expected ineligible for unknown calendar")
        }
        XCTAssertTrue(noPlan.issues.map(\.code.rawValue).contains("unknown_calendar_cannot_assert_freshness"))
        XCTAssertFalse(noPlan.issues.contains { $0.code == .staleData })
    }

    func testFormingHeadIsSeqZeroAndExcludedFromSnapshot() throws {
        let window = try closedWindow(for: shanghai, includeFormingHead: true)
        let outcome = evaluate(security: shanghai, bars: window.bars, now: window.now)
        let snapshot = try eligible(outcome)
        let gate = RepositoryKlineMapping.gateInput(from: outcome.mapping)
        XCTAssertEqual(outcome.mapping.hasFormingHead, true)
        XCTAssertEqual(outcome.mapping.bars.first?.seq, 0)
        XCTAssertEqual(outcome.mapping.bars.first?.closed, false)
        XCTAssertEqual(gate.count, RepositoryKlineMapping.requiredClosedBarCount + 1)
        XCTAssertEqual(gate.first?.closed, false)
        XCTAssertEqual(gate.first?.seq, 0)
        XCTAssertEqual(gate.dropFirst().count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertTrue(gate.dropFirst().allSatisfy(\.closed))
        XCTAssertFalse(snapshot.closedBars.contains { !$0.closed })
        XCTAssertFalse(snapshot.closedBars.contains { $0.seq == 0 })
        XCTAssertEqual(snapshot.closedBars.first?.seq, 1)
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertTrue(snapshot.isPureClosed)
    }

    func testSameDayBarIsClosedAfterSessionEnds() throws {
        let window = try closedWindow(for: shanghai, includeFormingHead: true)
        let formingDate = try XCTUnwrap(window.bars.last?.date)
        let afterClose = try sessionClock(formingDate, market: .sh, afterClose: true)
        XCTAssertEqual(MarketClock.status(for: .sh, at: afterClose), .closed)

        let outcome = evaluate(security: shanghai, bars: window.bars, now: afterClose)
        let snapshot = try eligible(outcome)
        XCTAssertEqual(outcome.mapping.hasFormingHead, false)
        XCTAssertEqual(outcome.mapping.bars.first?.closed, true)
        XCTAssertEqual(outcome.mapping.bars.first?.seq, 1)
        XCTAssertEqual(
            try XCTUnwrap(snapshot.closedBars.first).tsOpen,
            formingDate.timeIntervalSince1970 * 1_000,
            accuracy: 0.5
        )
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
    }

    func testGateInputIsExactNewestWindowByPosition() throws {
        let closed = try closedWindow(for: shanghai, closedCount: RepositoryKlineMapping.fetchBarCount)
        let afterClose = try sessionClock(try XCTUnwrap(closed.bars.last?.date), market: .sh, afterClose: true)
        let closedMapping = RepositoryKlineMapping.mapBars(closed.bars, market: .sh, now: afterClose)
        XCTAssertEqual(closedMapping.hasFormingHead, false)
        let closedGate = RepositoryKlineMapping.gateInput(from: closedMapping)
        XCTAssertEqual(closedGate.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertEqual(closedGate.map(\.tsOpen), Array(closedMapping.bars.prefix(RepositoryKlineMapping.requiredClosedBarCount).map(\.tsOpen)))
        XCTAssertNotEqual(
            closedGate.last?.tsOpen,
            closedMapping.bars.last?.tsOpen
        )

        let forming = try closedWindow(for: shanghai, includeFormingHead: true)
        let formingMapping = RepositoryKlineMapping.mapBars(forming.bars, market: .sh, now: forming.now)
        XCTAssertEqual(formingMapping.hasFormingHead, true)
        let formingGate = RepositoryKlineMapping.gateInput(from: formingMapping)
        XCTAssertEqual(formingGate.count, RepositoryKlineMapping.requiredClosedBarCount + 1)
        XCTAssertEqual(formingGate.map(\.tsOpen), formingMapping.bars.map(\.tsOpen))
        XCTAssertEqual(formingGate.first?.closed, false)
    }

    func testExtraOldestContinuityGapIsIgnoredAfterClose() throws {
        let packed = try closedWindow(
            for: shanghai,
            closedCount: RepositoryKlineMapping.fetchBarCount + 1
        )
        let newest120 = Array(packed.bars.suffix(RepositoryKlineMapping.requiredClosedBarCount))
        let extra = packed.bars[0]
        let bars = [extra] + newest120
        let now = try sessionClock(try XCTUnwrap(newest120.last?.date), market: .sh, afterClose: true)
        XCTAssertEqual(MarketClock.status(for: .sh, at: now), .closed)

        let outcome = evaluate(security: shanghai, bars: bars, now: now)
        let gate = RepositoryKlineMapping.gateInput(from: outcome.mapping)
        let snapshot = try eligible(outcome)
        XCTAssertEqual(outcome.mapping.bars.count, RepositoryKlineMapping.fetchBarCount)
        XCTAssertEqual(outcome.mapping.hasFormingHead, false)
        XCTAssertEqual(gate.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertFalse(gate.contains { abs($0.tsOpen - extra.date.timeIntervalSince1970 * 1_000) < 0.5 })
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertEqual(
            try XCTUnwrap(snapshot.closedBars.last).tsOpen,
            newest120.first!.date.timeIntervalSince1970 * 1_000,
            accuracy: 0.5
        )
    }

    func testExcludedOldestClosedBarDefectsDoNotPolluteNewestWindow() throws {
        let packed = try closedWindow(
            for: shanghai,
            closedCount: RepositoryKlineMapping.fetchBarCount + 1
        )
        let newest120 = Array(packed.bars.suffix(RepositoryKlineMapping.requiredClosedBarCount))
        let extraDate = packed.bars[0].date
        let extra = repoBar(date: extraDate, open: 10.2, high: 9.5, low: 11.0, close: .infinity)
        let extraDefects = RepositoryKlineMapping.sourceDefects(in: [extra])
        XCTAssertEqual(extraDefects.rawHighBelowLow, true)
        XCTAssertEqual(extraDefects.rawNonFiniteOHLC, true)

        let bars = [extra] + newest120
        let now = try sessionClock(try XCTUnwrap(newest120.last?.date), market: .sh, afterClose: true)
        let outcome = evaluate(security: shanghai, bars: bars, now: now)
        let gate = RepositoryKlineMapping.gateInput(from: outcome.mapping)
        let windowRepo = RepositoryKlineMapping.repositoryBarsMatchingGateInput(
            bars,
            hasFormingHead: outcome.mapping.hasFormingHead
        )
        let windowDefects = RepositoryKlineMapping.sourceDefects(in: windowRepo)

        XCTAssertEqual(outcome.mapping.hasFormingHead, false)
        XCTAssertEqual(gate.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertFalse(gate.contains { abs($0.tsOpen - extraDate.timeIntervalSince1970 * 1_000) < 0.5 })
        XCTAssertEqual(windowDefects.rawHighBelowLow, false)
        XCTAssertEqual(windowDefects.rawNonFiniteOHLC, false)
        XCTAssertEqual(outcome.mapping.rawHighBelowLow, false)
        XCTAssertEqual(outcome.mapping.rawNonFiniteOHLC, false)
        let snapshot = try eligible(outcome)
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertFalse(snapshot.closedBars.contains { abs($0.tsOpen - extraDate.timeIntervalSince1970 * 1_000) < 0.5 })

        var consecutive = try closedWindow(for: shanghai, closedCount: RepositoryKlineMapping.fetchBarCount)
        let oldest = consecutive.bars[0]
        consecutive.bars[0] = repoBar(date: oldest.date, open: 10.2, high: 9.5, low: 11.0, close: .infinity)
        let consecutiveNow = try sessionClock(try XCTUnwrap(consecutive.bars.last?.date), market: .sh, afterClose: true)
        let consecutiveOutcome = evaluate(security: shanghai, bars: consecutive.bars, now: consecutiveNow)
        XCTAssertEqual(consecutiveOutcome.mapping.rawHighBelowLow, false)
        XCTAssertEqual(consecutiveOutcome.mapping.rawNonFiniteOHLC, false)
        XCTAssertEqual(try eligible(consecutiveOutcome).closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
    }

    func testDefectsInsideNewestClosedWindowRemainIdentifiable() throws {
        let packed = try closedWindow(
            for: shanghai,
            closedCount: RepositoryKlineMapping.fetchBarCount + 4
        )
        let extra = packed.bars[0]
        let newest121 = Array(packed.bars.suffix(RepositoryKlineMapping.fetchBarCount))
        let now = try sessionClock(try XCTUnwrap(newest121.last?.date), market: .sh, afterClose: true)

        var gapped = newest121
        gapped.remove(at: gapped.count - 8)
        let gapOutcome = evaluate(security: shanghai, bars: [extra] + gapped, now: now)
        XCTAssertTrue(gapOutcome.issueCodes.map(\.rawValue).contains("continuity_gap"))
        XCTAssertFalse(gapOutcome.diagnostics.isBlocking(.continuityGap))
        XCTAssertGreaterThanOrEqual(try eligible(gapOutcome).closedBars.count, AgentKlineQualityDiagnostics.minimumModelClosedBarCount)

        var inverted = Array(packed.bars.suffix(RepositoryKlineMapping.requiredClosedBarCount))
        let last = inverted.removeLast()
        inverted.append(repoBar(date: last.date, open: 10.2, high: 9.5, low: 11.0, close: 10.4))
        let invertOutcome = evaluate(security: shanghai, bars: [extra] + inverted, now: now)
        XCTAssertEqual(invertOutcome.mapping.rawHighBelowLow, true)
        XCTAssertTrue(invertOutcome.issueCodes.map(\.rawValue).contains("invalid_ohlc_consistency"))
        XCTAssertFalse(invertOutcome.diagnostics.isBlocking(.invalidOHLCConsistency))
        XCTAssertEqual(try eligible(invertOutcome).closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)

        var infinite = Array(packed.bars.suffix(RepositoryKlineMapping.requiredClosedBarCount))
        let newest = infinite.removeLast()
        infinite.append(repoBar(date: newest.date, open: newest.open, high: newest.high, low: newest.low, close: .infinity))
        let infOutcome = evaluate(security: shanghai, bars: [extra] + infinite, now: now)
        XCTAssertEqual(infOutcome.mapping.rawNonFiniteOHLC, true)
        XCTAssertTrue(infOutcome.issueCodes.map(\.rawValue).contains("non_finite_ohlc"))
        XCTAssertFalse(infOutcome.diagnostics.isBlocking(.nonFiniteOHLC))
        XCTAssertEqual(try eligible(infOutcome).closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
    }

    func testFormingBarInSnapshotContractIsPreserved() throws {
        XCTAssertEqual(DataQualityIssueCode.formingBarInSnapshot.rawValue, "forming_bar_in_snapshot")

        let session = RepositoryKlineMapping.sessionRules(for: .sh)
        let formingDate = try currentOrNextTradingOpen(for: .sh, session: session)
        let previous = try XCTUnwrap(
            previousTradingOpens(before: formingDate, count: 1, session: session).last
        )
        let forming = KlineBar(
            seq: 0,
            tsOpen: formingDate.timeIntervalSince1970 * 1_000,
            open: 10,
            high: 11,
            low: 9,
            close: 10.5,
            volume: 1,
            closed: false
        )
        let closed = KlineBar(
            seq: 1,
            tsOpen: previous.timeIntervalSince1970 * 1_000,
            open: 10,
            high: 11,
            low: 9,
            close: 10.5,
            volume: 1,
            closed: true
        )
        let snapshot = AnalysisSnapshot(
            series: RepositoryKlineMapping.makeSeries(
                security: shanghai,
                providerID: "contract",
                adjustment: .qfq
            ),
            closedBars: [forming, closed],
            provenance: SnapshotProvenance.from(
                series: RepositoryKlineMapping.makeSeries(
                    security: shanghai,
                    providerID: "contract",
                    adjustment: .qfq
                ),
                trustTier: .unofficial,
                requestTimeUTC: Date(timeIntervalSince1970: 1_800_000_000)
            ),
            k1OpenTimeUTCMs: forming.tsOpen
        )
        XCTAssertFalse(snapshot.isPureClosed)

        let stripped = DataQualityGate.closedBarsOnly(
            [forming, closed],
            timeframe: RepositoryKlineMapping.timeframe,
            nowMs: Int(forming.tsOpen) + 3_600_000
        )
        XCTAssertEqual(stripped.map(\.seq), [1])
        XCTAssertTrue(stripped.allSatisfy(\.closed))
    }

    // MARK: - Market / session / sequence mapping

    func testShanghaiHongKongAndUSSessionsTimezoneAndSequence() throws {
        let cases: [(SecurityID, String, String, String)] = [
            (shanghai, "cn_a_share", "Asia/Shanghai", "SSE"),
            (shenzhen, "cn_a_share", "Asia/Shanghai", "SZSE"),
            (hongKong, "hk_equity", "Asia/Hong_Kong", "HKEX"),
            (unitedStates, "us_equity", "America/New_York", "NYSE"),
        ]
        for (security, sessionKey, timeZone, venue) in cases {
            let window = try closedWindow(for: security)
            let outcome = evaluate(security: security, bars: window.bars, now: window.now)
            let snapshot = try eligible(outcome)
            XCTAssertEqual(snapshot.series.session.sessionKey, sessionKey, security.id)
            XCTAssertEqual(snapshot.series.session.ianaTimeZone, timeZone, security.id)
            XCTAssertEqual(snapshot.series.instrument.exchangeOrVenue, venue, security.id)
            XCTAssertEqual(snapshot.series.instrument.sourceSymbol, security.code, security.id)
            XCTAssertEqual(snapshot.series.priceAdjustmentPolicy, .forwardAdjusted, security.id)
            XCTAssertGreaterThan(snapshot.closedBars[0].tsOpen, 1e11, security.id)
            XCTAssertEqual(
                snapshot.closedBars[0].tsOpen,
                window.bars.last!.date.timeIntervalSince1970 * 1_000,
                accuracy: 0.5,
                security.id
            )
            XCTAssertEqual(snapshot.closedBars.map(\.seq), Array(1...RepositoryKlineMapping.requiredClosedBarCount), security.id)
            XCTAssertEqual(outcome.mapping.bars.map(\.tsOpen), window.bars.reversed().map { $0.date.timeIntervalSince1970 * 1_000 })
        }
    }

    func testMappingSortsAndDeduplicatesBeforeTheGate() throws {
        let window = try closedWindow(for: shanghai, closedCount: 3)
        let disordered = [window.bars[0], window.bars[2], window.bars[1]]
        let mapped = RepositoryKlineMapping.mapBars(disordered, market: .sh, now: window.now)
        XCTAssertEqual(
            mapped.bars.map(\.tsOpen),
            disordered.sorted { $0.date < $1.date }.reversed().map { $0.date.timeIntervalSince1970 * 1_000 }
        )
        XCTAssertEqual(
            RepositoryKlineMapping.gateInput(from: mapped).map(\.tsOpen),
            mapped.bars.map(\.tsOpen)
        )
        let unique = Set(disordered.map(\.date))
        XCTAssertEqual(mapped.bars.count, disordered.count)
        XCTAssertEqual(unique.count, 3)
    }

    // MARK: - Fetch contract

    func testFetchUsesFixedDailyWindowAndPrefersQfq() async throws {
        let repository = RecordingKlineRepository(result: .success([]))
        let outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: shanghai,
            repository: repository,
            dataSourceKind: .automatic,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )
        XCTAssertEqual(repository.calls.count, 1)
        XCTAssertEqual(repository.calls.first?.period, .day)
        XCTAssertEqual(repository.calls.first?.count, RepositoryKlineMapping.fetchBarCount)
        XCTAssertEqual(repository.calls.first?.adjust, .qfq)
        XCTAssertEqual(outcome.fetchFacts?.allowsFallback, true)
        XCTAssertEqual(outcome.fetchFacts?.intendedSource, .tencent)
        XCTAssertEqual(outcome.fetchFacts?.adjustment, .qfq)
        XCTAssertEqual(outcome.fetchFacts?.priceAdjustmentPolicy, .forwardAdjusted)
        XCTAssertEqual(outcome.issueCodes, [.emptyBars])
        guard case .failed(.noUsableBars) = outcome else {
            return XCTFail("empty fetch must be a technical failure, got \(outcome)")
        }
    }

    func testFetchAndEvaluateEligibleSnapshotDropsFormingHead() async throws {
        let window = try closedWindow(for: shanghai, includeFormingHead: true)
        let repository = RecordingKlineRepository(result: .success(window.bars))
        let outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: shanghai,
            repository: repository,
            dataSourceKind: .automatic,
            now: window.now,
            calendar: calendar
        )
        XCTAssertEqual(repository.calls.first?.period, .day)
        XCTAssertEqual(repository.calls.first?.count, RepositoryKlineMapping.fetchBarCount)
        XCTAssertEqual(repository.calls.first?.adjust, .qfq)
        let snapshot = try eligible(outcome)
        XCTAssertEqual(window.bars.count, RepositoryKlineMapping.fetchBarCount)
        XCTAssertEqual(outcome.mapping.hasFormingHead, true)
        XCTAssertEqual(snapshot.closedBars.count, RepositoryKlineMapping.requiredClosedBarCount)
        XCTAssertFalse(snapshot.closedBars.contains { $0.seq == 0 || !$0.closed })
        XCTAssertEqual(snapshot.closedBars.first?.seq, 1)
        XCTAssertGreaterThan(snapshot.closedBars[0].tsOpen, 1e11)
        XCTAssertEqual(snapshot.series.priceAdjustmentPolicy, .forwardAdjusted)
    }

    func testYahooUSStillSelectsQfqAsFirstSupportedForwardAdjust() throws {
        XCTAssertEqual(
            RepositoryKlineMapping.selectAdjustment(market: .us, mode: .yahoo),
            .qfq
        )
        XCTAssertEqual(
            ChartCapabilityMatrix.supportedAdjustments(period: .day, market: .us, mode: .yahoo),
            [.qfq, .none]
        )
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: unitedStates,
            dataSourceKind: .yahoo,
            repositoryName: "Yahoo Finance",
            repositoryCacheIdentity: "router.yahoo"
        ).get()
        XCTAssertEqual(facts.adjustment, .qfq)
        XCTAssertEqual(facts.priceAdjustmentPolicy, .forwardAdjusted)
        XCTAssertEqual(facts.intendedSource, .yahoo)
        XCTAssertEqual(facts.allowsFallback, false)
        XCTAssertEqual(facts.period, .day)
        XCTAssertEqual(facts.count, RepositoryKlineMapping.fetchBarCount)
    }

    func testAutomaticUSRouterSourceIsYahooAndAllowsFallback() throws {
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: unitedStates,
            dataSourceKind: .automatic,
            repositoryName: "自动路由",
            repositoryCacheIdentity: "router.automatic"
        ).get()
        XCTAssertEqual(facts.intendedSource, .yahoo)
        XCTAssertEqual(facts.allowsFallback, true)
        XCTAssertEqual(facts.adjustment, .qfq)
        XCTAssertEqual(facts.priceAdjustmentPolicy, .forwardAdjusted)
    }

    func testCancellationIsRethrown() async {
        let repository = RecordingKlineRepository(result: .failure(CancellationError()))
        do {
            _ = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
                security: shanghai,
                repository: repository,
                dataSourceKind: .automatic
            )
            XCTFail("cancellation must not become fetchFailed")
        } catch is CancellationError {
            XCTAssertEqual(repository.calls.count, 1)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testFetchFailureIsNotSwallowed() async throws {
        let repository = RecordingKlineRepository(
            result: .failure(DataSourceError.badResponse("kline 无数据"))
        )
        let outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: hongKong,
            repository: repository,
            dataSourceKind: .tencent
        )
        guard case .failed(.fetchFailed(let message, let facts)) = outcome else {
            return XCTFail("expected fetch failure, got \(outcome)")
        }
        XCTAssertTrue(message.contains("kline 无数据"))
        XCTAssertEqual(facts.intendedSource, .tencent)
        XCTAssertEqual(facts.allowsFallback, false)
        XCTAssertEqual(repository.calls.first?.adjust, .qfq)
    }

    func testUnsupportedFetchIsExpressedExplicitly() async throws {
        let repository = RecordingKlineRepository(
            name: "Yahoo Finance",
            result: .failure(DataSourceError.unsupported(capability: "后复权K线", provider: "Yahoo Finance"))
        )
        let outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: unitedStates,
            repository: repository,
            dataSourceKind: .yahoo
        )
        guard case .failed(.unsupported(let capability, let provider, let facts)) = outcome else {
            return XCTFail("expected unsupported, got \(outcome)")
        }
        XCTAssertEqual(capability, "后复权K线")
        XCTAssertEqual(provider, "Yahoo Finance")
        XCTAssertEqual(facts.intendedSource, .yahoo)
        XCTAssertEqual(facts.allowsFallback, false)
    }

    func testAllSourcesFailedIsExpressedAsFetchFailure() async throws {
        let repository = RecordingKlineRepository(
            name: "自动路由",
            cacheIdentity: "router.automatic",
            result: .failure(DataSourceError.allSourcesFailed("腾讯: timeout; Yahoo: timeout"))
        )
        let outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: shanghai,
            repository: repository,
            dataSourceKind: .automatic
        )
        guard case .failed(.fetchFailed(let message, let facts)) = outcome else {
            return XCTFail("expected all-sources failure, got \(outcome)")
        }
        XCTAssertTrue(message.contains("腾讯"))
        XCTAssertEqual(facts.allowsFallback, true)
        XCTAssertEqual(facts.intendedSource, .tencent)
        XCTAssertEqual(facts.repositoryCacheIdentity, "router.automatic")
    }

    func testRepositoryFetchClassificationKeepsTypedRecoveryBoundaries() async throws {
        let cases: [(Error, AgentAnalysisFailureCategory, AgentAnalysisFailureReason, AgentAnalysisFailureRecovery, AgentBridgeFailureCause?)] = [
            (
                DataSourceError.badResponse("HTTP 400: malformed payload"),
                .unrecoverable,
                .unexpected,
                .none,
                .repositoryHTTP(status: 400)
            ),
            (
                DataSourceError.allSourcesFailed("腾讯: timeout; Yahoo: timeout"),
                .unrecoverable,
                .unexpected,
                .none,
                .repositoryAllSources
            ),
            (
                DataSourceError.badResponse("malformed payload"),
                .contract,
                .contractExhausted,
                .retry(.dailyKline),
                .repositoryDecode
            ),
            (
                NSError(domain: "FinanceTests.Repository", code: 77, userInfo: [NSLocalizedDescriptionKey: "unknown"]),
                .unrecoverable,
                .unexpected,
                .none,
                .repositoryLoad
            ),
            (
                DataSourceError.timeout(provider: "test provider"),
                .network,
                .requestTimedOut,
                .retry(.dailyKline),
                .providerTransport
            ),
            (
                DataSourceError.network(URLError(.notConnectedToInternet)),
                .network,
                .networkUnavailable,
                .retry(.dailyKline),
                .providerTransport
            ),
            (
                DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad JSON")),
                .contract,
                .contractExhausted,
                .retry(.dailyKline),
                .repositoryDecode
            ),
        ]

        for (error, category, reason, recovery, cause) in cases {
            let repository = RecordingKlineRepository(result: .failure(error))
            let outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
                security: shanghai,
                repository: repository,
                dataSourceKind: .automatic
            )
            guard case .failed(let bridgeFailure) = outcome else {
                return XCTFail("expected typed fetch failure, got \(outcome)")
            }
            let failure = AgentAnalysisFailure.repository(bridgeFailure)
            XCTAssertEqual(failure.category, category, String(describing: error))
            XCTAssertEqual(failure.reason, reason, String(describing: error))
            XCTAssertEqual(failure.recovery, recovery, String(describing: error))
            XCTAssertEqual(failure.cause, cause, String(describing: error))
        }
    }

    func testAllSourcesFailedAggregateUsesSafeNonRetryRepositoryFailure() {
        let aggregateDetail = "腾讯: provider-secret-body; Yahoo: HTTP 503"
        let error = DataSourceError.allSourcesFailed(aggregateDetail)
        let classification = AgentBridgeFailureClassifier.classify(error)

        XCTAssertEqual(classification, .allSources(diagnostic: "all_sources_failed"))
        XCTAssertEqual(
            AgentBridgeFailureClassifier.disposition(for: classification),
            .unrecoverable
        )

        let failure = AgentAnalysisFailure.thrownLoadError(error)
        XCTAssertEqual(failure.category, .unrecoverable)
        XCTAssertEqual(failure.reason, .unexpected)
        XCTAssertEqual(failure.recovery, .none)
        XCTAssertEqual(failure.cause, .repositoryAllSources)

        let userCopy = AgentAnalysisPipelinePresentation.failureAccessibilityLabel(
            failure,
            locale: Locale(identifier: "en")
        )
        XCTAssertFalse(userCopy.contains(aggregateDetail))
        XCTAssertFalse(userCopy.localizedCaseInsensitiveContains("network"))
        XCTAssertFalse(userCopy.localizedCaseInsensitiveContains("retry"))
    }

    func testRepositoryCancellationIsSuppressedAsCancellation() {
        let errors: [Error] = [
            URLError(.cancelled),
            DataSourceError.network(URLError(.cancelled)),
        ]
        for error in errors {
            XCTAssertEqual(AgentBridgeFailureClassifier.classify(error), .cancelled)
            XCTAssertEqual(
                AgentBridgeFailureClassifier.disposition(for: .cancelled),
                .cancelled
            )
            XCTAssertTrue(AgentAnalysisFailure.thrownLoadError(error).isCancellation)
            XCTAssertNil(AgentFollowUpFailure.classify(error))
        }
    }

    // MARK: - Helpers

    private func evaluate(
        security: SecurityID,
        bars: [KLineBar],
        now: Date,
        mode: DataSourceKind = .automatic
    ) -> RepositoryKlineQualityOutcome {
        let facts = try! RepositoryKlineQualityPipeline.makeFetchFacts(
            security: security,
            dataSourceKind: mode,
            repositoryName: "contract-repository",
            repositoryCacheIdentity: "contract-repository"
        ).get()
        return RepositoryKlineQualityPipeline.evaluate(
            bars: bars,
            security: security,
            fetch: facts,
            now: now,
            calendar: calendar
        )
    }

    private func eligible(_ outcome: RepositoryKlineQualityOutcome) throws -> AnalysisSnapshot {
        guard case .eligible(let snapshot, _, _, _) = outcome else {
            XCTFail("expected eligible, got \(outcome)")
            throw OutcomeError.unexpected
        }
        return snapshot
    }

    private func closedWindow(
        for security: SecurityID,
        closedCount: Int = RepositoryKlineMapping.requiredClosedBarCount,
        includeFormingHead: Bool = false
    ) throws -> (bars: [KLineBar], now: Date) {
        let dates = try tradingDates(for: security, count: closedCount, includeFormingHead: includeFormingHead)
        let closedDates = includeFormingHead ? Array(dates.dropLast()) : dates
        let formingDate = includeFormingHead ? dates.last : nil
        var bars = closedDates.enumerated().map { index, date in
            repoBar(
                date: date,
                open: 10 + Double(index) * 0.01,
                high: 10.8 + Double(index) * 0.01,
                low: 9.4 + Double(index) * 0.01,
                close: 10.3 + Double(index) * 0.01
            )
        }
        if let formingDate {
            bars.append(repoBar(date: formingDate, open: 12, high: 12.4, low: 11.8, close: 12.1))
            return (bars, try sessionClock(formingDate, market: security.market, afterClose: false))
        }
        let last = try XCTUnwrap(closedDates.last)
        return (bars, last.addingTimeInterval(86_400 + 3_600))
    }

    private func tradingDates(
        for security: SecurityID,
        count: Int,
        includeFormingHead: Bool = false
    ) throws -> [Date] {
        let session = RepositoryKlineMapping.sessionRules(for: security.market)
        if includeFormingHead {
            let forming = try currentOrNextTradingOpen(for: security.market, session: session)
            let closed = try previousTradingOpens(
                before: forming,
                count: count,
                session: session
            )
            return closed + [forming]
        }
        let start = try XCTUnwrap(sessionStart(for: security.market))
        var cursor = start.timeIntervalSince1970 * 1_000
        var dates = [start]
        while dates.count < count {
            let next = calendar.expectedNextOpenMs(
                afterOpenMs: cursor,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            )
            let nextMs = try XCTUnwrap(next)
            dates.append(Date(timeIntervalSince1970: nextMs / 1_000))
            cursor = nextMs
        }
        XCTAssertEqual(dates.count, count)
        return dates
    }

    /// Core's 1d safety net uses the real wall clock, so a forming head must still be open there.
    private func currentOrNextTradingOpen(for market: Market, session: MarketSessionRules) throws -> Date {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = market.exchangeTimeZone
        let today = gregorian.startOfDay(for: Date())
        var cursor = today.addingTimeInterval(-7 * 86_400).timeIntervalSince1970 * 1_000
        let todayMs = today.timeIntervalSince1970 * 1_000
        for _ in 0..<20 {
            let next = try XCTUnwrap(calendar.expectedNextOpenMs(
                afterOpenMs: cursor,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            ))
            if next + 1 >= todayMs {
                return Date(timeIntervalSince1970: next / 1_000)
            }
            cursor = next
        }
        XCTFail("could not locate current/next trading open for \(market)")
        throw OutcomeError.unexpected
    }

    private func previousTradingOpens(
        before forming: Date,
        count: Int,
        session: MarketSessionRules
    ) throws -> [Date] {
        let formingMs = forming.timeIntervalSince1970 * 1_000
        var cursor = formingMs - 400 * 86_400 * 1_000
        var opens: [Double] = []
        while opens.count < 400 {
            guard let next = calendar.expectedNextOpenMs(
                afterOpenMs: cursor,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            ) else { break }
            if next + 1 >= formingMs { break }
            opens.append(next)
            cursor = next
        }
        XCTAssertGreaterThanOrEqual(opens.count, count)
        return Array(opens.suffix(count)).map { Date(timeIntervalSince1970: $0 / 1_000) }
    }

    private func sessionStart(for market: Market) throws -> Date {
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: market.exchangeTimeZone)
        return try XCTUnwrap(formatter.date(from: "2025-06-03"))
    }

    private func sessionClock(_ day: Date, market: Market, afterClose: Bool) throws -> Date {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = market.exchangeTimeZone
        let session = try XCTUnwrap(afterClose ? market.tradingSessions.last : market.tradingSessions.first)
        let minute = afterClose ? session.closeMinute + 1 : session.openMinute + 30
        return try XCTUnwrap(gregorian.date(
            bySettingHour: minute / 60,
            minute: minute % 60,
            second: 0,
            of: day
        ))
    }

    private func repoBar(
        date: Date,
        open: Double,
        high: Double,
        low: Double,
        close: Double,
        volume: Double = 1_000,
        amount: Double? = 10_000
    ) -> KLineBar {
        KLineBar(date: date, open: open, high: high, low: low, close: close, volume: volume, amount: amount)
    }

    private enum OutcomeError: Error { case unexpected }
}

private struct UnknownSessionCalendar: TradingCalendarProviding {
    func isCalendarKnown(forExchange exchange: String) -> Bool { false }
}

private extension KLineBar {
    var normalizedCompatibleHigh: Double { max(high, low) }
    var normalizedCompatibleLow: Double { min(high, low) }
}

private final class RecordingKlineRepository: MarketDataProvider {
    let name: String
    let cacheIdentity: String
    let result: Result<[KLineBar], Error>
    private let recordedCalls = OSAllocatedUnfairLock<[(security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust)]>(initialState: [])

    var calls: [(security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust)] {
        recordedCalls.withLock { $0 }
    }

    init(
        name: String = "contract-repository",
        cacheIdentity: String = "contract-repository",
        result: Result<[KLineBar], Error>
    ) {
        self.name = name
        self.cacheIdentity = cacheIdentity
        self.result = result
    }

    func kline(
        for security: SecurityID,
        period: KLinePeriod,
        count: Int,
        adjust: KLineAdjust
    ) async throws -> [KLineBar] {
        recordedCalls.withLock { $0.append((security, period, count, adjust)) }
        return try result.get()
    }

    func quotes(for securities: [SecurityID]) async throws -> [Quote] { [] }
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        throw DataSourceError.unsupported(capability: "快照", provider: name)
    }
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        throw DataSourceError.unsupported(capability: "分时", provider: name)
    }
    func tickTrades(for security: SecurityID) async throws -> [TickTrade] {
        throw DataSourceError.unsupported(capability: "逐笔", provider: name)
    }
    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        throw DataSourceError.unsupported(capability: "排行榜", provider: name)
    }
    func boards(kind: BoardKind) async throws -> [BoardItem] {
        throw DataSourceError.unsupported(capability: "板块", provider: name)
    }
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
        throw DataSourceError.unsupported(capability: "成分股", provider: name)
    }
    func search(keyword: String) async throws -> [SearchResult] { [] }
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        throw DataSourceError.unsupported(capability: "资讯", provider: name)
    }
    func profile(for security: SecurityID) async throws -> StockProfile {
        throw DataSourceError.unsupported(capability: "概况", provider: name)
    }
    func ipoCalendar() async throws -> [IPOItem] {
        throw DataSourceError.unsupported(capability: "新股", provider: name)
    }
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
        throw DataSourceError.unsupported(capability: "股池", provider: name)
    }
}
