import XCTest
@testable import Finance

// MARK: - Indicators

final class IndicatorContractTests: XCTestCase {
    private func bar(close: Double, high: Double? = nil, low: Double? = nil, open: Double? = nil) -> KLineBar {
        KLineBar(
            date: Date(timeIntervalSince1970: close * 86_400),
            open: open ?? close,
            high: high ?? close,
            low: low ?? close,
            close: close,
            volume: 1_000,
            amount: nil
        )
    }

    func testMovingAverageLeavesPrefixNilUntilPeriodIsFilled() {
        let bars = [1, 2, 3, 4, 5].map { bar(close: Double($0)) }
        let ma = Indicators.ma(bars, period: 3)
        XCTAssertNil(ma[0])
        XCTAssertNil(ma[1])
        XCTAssertEqual(ma[2]!, 2.0, accuracy: 1e-9)
        XCTAssertEqual(ma[3]!, 3.0, accuracy: 1e-9)
        XCTAssertEqual(ma[4]!, 4.0, accuracy: 1e-9)
    }

    func testMovingAverageInsufficientHistoryIsAllNil() {
        let bars = [1, 2].map { bar(close: Double($0)) }
        XCTAssertTrue(Indicators.ma(bars, period: 5).allSatisfy { $0 == nil })
        XCTAssertTrue(Indicators.ma([], period: 5).isEmpty || Indicators.ma([], period: 5).allSatisfy { $0 == nil })
    }

    func testBollingerUsesPopulationStyleDeviationAgainstKnownSeries() {
        // closes 1,2,3; period 2, k=2
        // index1 mid=1.5 std=sqrt(((1-1.5)^2+(2-1.5)^2)/2)=0.5 → upper=2.5 lower=0.5
        // index2 mid=2.5 std=0.5 → upper=3.5 lower=1.5
        let bars = [1, 2, 3].map { bar(close: Double($0)) }
        let boll = Indicators.boll(bars, period: 2, k: 2)
        XCTAssertNil(boll.mid[0])
        XCTAssertEqual(boll.mid[1]!, 1.5, accuracy: 1e-9)
        XCTAssertEqual(boll.upper[1]!, 2.5, accuracy: 1e-9)
        XCTAssertEqual(boll.lower[1]!, 0.5, accuracy: 1e-9)
        XCTAssertEqual(boll.mid[2]!, 2.5, accuracy: 1e-9)
        XCTAssertEqual(boll.upper[2]!, 3.5, accuracy: 1e-9)
        XCTAssertEqual(boll.lower[2]!, 1.5, accuracy: 1e-9)
    }

    func testMACDProducesEqualLengthSeriesAndZeroHistogramWhenFlat() {
        let bars = (0..<40).map { _ in bar(close: 10) }
        let macd = Indicators.macd(bars)
        XCTAssertEqual(macd.dif.count, bars.count)
        XCTAssertEqual(macd.dea.count, bars.count)
        XCTAssertEqual(macd.bar.count, bars.count)
        XCTAssertEqual(macd.dif.last!, 0, accuracy: 1e-9)
        XCTAssertEqual(macd.dea.last!, 0, accuracy: 1e-9)
        XCTAssertEqual(macd.bar.last!, 0, accuracy: 1e-9)
    }

    func testKDJStartsNearNeutralAndRespondsToStrongUptrend() {
        var bars: [KLineBar] = []
        for i in 0..<12 {
            let close = Double(10 + i)
            bars.append(bar(close: close, high: close + 0.5, low: close - 0.5, open: close - 0.2))
        }
        let kdj = Indicators.kdj(bars, period: 9)
        XCTAssertEqual(kdj.k.count, bars.count)
        XCTAssertEqual(kdj.k[0], 50, accuracy: 1e-9)
        // After a sustained uptrend J should sit well above the neutral 50 band.
        XCTAssertGreaterThan(kdj.j.last!, 80)
    }

    func testRSIIsNilUntilPeriodFilledAndHitsHundredOnOneWayGains() {
        let bars = (0..<10).map { bar(close: Double(10 + $0)) }
        let rsi = Indicators.rsi(bars, period: 6)
        XCTAssertNil(rsi[0])
        XCTAssertNil(rsi[5])
        XCTAssertEqual(rsi[6]!, 100, accuracy: 1e-9)
        XCTAssertEqual(rsi[9]!, 100, accuracy: 1e-9)
    }

    func testRSIInsufficientHistoryReturnsAllNil() {
        let bars = [1, 2].map { bar(close: Double($0)) }
        XCTAssertTrue(Indicators.rsi(bars, period: 14).allSatisfy { $0 == nil })
    }
}

// MARK: - Layout & inspection

final class MinuteLayoutAndInspectionTests: XCTestCase {
    private func point(day: String, hm: String, price: Double, volume: Double = 100) -> MinutePoint {
        let formatter = DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.sh.exchangeTimeZone)
        let time = formatter.date(from: "\(day) \(hm)")!
        return MinutePoint(time: time, price: price, avgPrice: price, volume: volume)
    }

    func testFiveDayLayoutCreatesDayBandsAndFiveMinuteSamplingStep() {
        // Two short sessions on adjacent trading days with ~5 minute cadence (Yahoo style).
        let points = [
            point(day: "20260801", hm: "0930", price: 10),
            point(day: "20260801", hm: "0935", price: 10.1),
            point(day: "20260801", hm: "0940", price: 10.2),
            point(day: "20260804", hm: "0930", price: 10.3),
            point(day: "20260804", hm: "0935", price: 10.4),
            point(day: "20260804", hm: "0940", price: 10.5),
        ]
        let layout = MinuteChartLayout.compute(points: points, market: .sh)
        XCTAssertEqual(layout.days.count, 2)
        XCTAssertEqual(layout.days[0].label, "08-01")
        XCTAssertEqual(layout.days[1].label, "08-04")
        XCTAssertEqual(layout.days[1].startIndex, 3)
        XCTAssertEqual(layout.samplingStepMinutes, 5, accuracy: 0.01)
        // Second day occupies its own equal-width band after the first day's expected slots.
        XCTAssertGreaterThan(layout.slots[3], layout.slots[2])
        XCTAssertEqual(layout.totalSlots % 2, 0)
    }

    func testNearestIndexHitsEdgesAndSkipsEmpty() {
        let points = [
            point(day: "20260803", hm: "0930", price: 10),
            point(day: "20260803", hm: "0931", price: 10.1),
            point(day: "20260803", hm: "0932", price: 10.2),
        ]
        let layout = MinuteChartLayout.compute(points: points, market: .sh)
        XCTAssertEqual(layout.nearestIndex(atX: 0, width: 100), 0)
        XCTAssertEqual(layout.nearestIndex(atX: 100, width: 100), 2)
        XCTAssertNil(MinuteChartLayout.compute(points: [], market: .sh).nearestIndex(atX: 10, width: 100))
    }

    func testSelectionClampsWhenSeriesShrinksDuringRefresh() {
        XCTAssertEqual(ChartSelection.clamped(12, count: 5), 4)
        XCTAssertEqual(ChartSelection.clamped(0, count: 5), 0)
        XCTAssertNil(ChartSelection.clamped(3, count: 0))
        XCTAssertNil(ChartSelection.clamped(nil, count: 10))
    }

    func testMinuteInspectionUsesPrevCloseBasisAndDropsZeroAvgPlaceholder() throws {
        let chart = MinuteChart(
            prevClose: 10,
            points: [
                MinutePoint(time: Date(timeIntervalSince1970: 1), price: 11, avgPrice: 0, volume: 200),
            ],
            market: .sh
        )
        let inspection = try XCTUnwrap(MinuteInspection.make(chart: chart, index: 0))
        XCTAssertEqual(inspection.changePercent!, 10, accuracy: 1e-9)
        XCTAssertNil(inspection.avgPrice)
        XCTAssertTrue(inspection.accessibilitySummary.contains("11"))
    }

    func testKLineInspectionUsesPreviousCloseForChangePercent() throws {
        let bars = [
            KLineBar(date: Date(timeIntervalSince1970: 1), open: 10, high: 11, low: 9, close: 10, volume: 100, amount: nil),
            KLineBar(date: Date(timeIntervalSince1970: 2), open: 10, high: 12, low: 10, close: 11, volume: 200, amount: nil),
        ]
        let inspection = try XCTUnwrap(KLineInspection.make(bars: bars, index: 1, market: .sh))
        XCTAssertEqual(inspection.changePercent!, 10, accuracy: 1e-9)
        XCTAssertTrue(inspection.accessibilitySummary.contains("开"))
    }

    func testSanitizerDropsNonFiniteAndZeroPlaceholders() {
        let points = ChartSeriesSanitizer.sanitizeMinutePoints([
            MinutePoint(time: Date(), price: 10, avgPrice: .nan, volume: 1),
            MinutePoint(time: Date(), price: 0, avgPrice: 1, volume: 1),
            MinutePoint(time: Date(), price: .infinity, avgPrice: 1, volume: 1),
            MinutePoint(time: Date(), price: 10.5, avgPrice: 10.4, volume: 2),
        ])
        XCTAssertEqual(points.count, 2)
        XCTAssertNil(points[0].avgPrice)
        XCTAssertEqual(points[1].price, 10.5, accuracy: 1e-9)

        let bars = ChartSeriesSanitizer.sanitizeBars([
            KLineBar(date: Date(), open: 1, high: 2, low: 0.5, close: 1.5, volume: 1, amount: nil),
            KLineBar(date: Date(), open: .nan, high: 2, low: 1, close: 1.5, volume: 1, amount: nil),
            KLineBar(date: Date(), open: 3, high: 2, low: 1, close: 1.5, volume: 1, amount: nil), // high < open
        ])
        XCTAssertEqual(bars.count, 1)
    }
}

// MARK: - Capability matrix

final class ChartCapabilityMatrixTests: XCTestCase {
    func testYahooRejectsBackwardAdjustmentAnd120MinuteBars() {
        XCTAssertFalse(
            ChartCapabilityMatrix.isAdjustmentSupported(
                .hfq, period: .day, market: .us, mode: .yahoo
            )
        )
        XCTAssertEqual(
            ChartCapabilityMatrix.supportedAdjustments(period: .day, market: .us, mode: .yahoo),
            [.qfq, .none]
        )
        XCTAssertFalse(
            ChartCapabilityMatrix.supportsKLine(period: .min120, market: .us, mode: .yahoo)
        )
        XCTAssertTrue(
            ChartCapabilityMatrix.supportsKLine(period: .min5, market: .us, mode: .yahoo)
        )
    }

    func testTencentMinuteKOnlyAShareAndNoUSFiveDay() {
        XCTAssertTrue(
            ChartCapabilityMatrix.supportsKLine(period: .min5, market: .sh, mode: .tencent)
        )
        XCTAssertFalse(
            ChartCapabilityMatrix.supportsKLine(period: .min5, market: .us, mode: .tencent)
        )
        XCTAssertFalse(
            ChartCapabilityMatrix.supportsKLine(period: .min120, market: .sh, mode: .tencent)
        )
        XCTAssertFalse(
            ChartCapabilityMatrix.supportsMinuteDays(5, market: .us, mode: .tencent)
        )
        XCTAssertTrue(
            ChartCapabilityMatrix.supportsMinuteDays(5, market: .sh, mode: .tencent)
        )
    }

    func testAutomaticModeCanServeUSFiveDayAndAShare120mViaFallback() {
        XCTAssertTrue(
            ChartCapabilityMatrix.supportsMinuteDays(5, market: .us, mode: .automatic)
        )
        XCTAssertTrue(
            ChartCapabilityMatrix.supportsKLine(period: .min120, market: .sh, mode: .automatic)
        )
        XCTAssertTrue(
            ChartCapabilityMatrix.supportsKLine(period: .min5, market: .hk, mode: .automatic)
        )
        // Automatic US primary is Yahoo — no hfq label that the primary source cannot serve.
        XCTAssertEqual(
            ChartCapabilityMatrix.supportedAdjustments(period: .day, market: .us, mode: .automatic),
            [.qfq, .none]
        )
        XCTAssertEqual(
            ChartCapabilityMatrix.supportedAdjustments(period: .day, market: .sh, mode: .automatic),
            KLineAdjust.allCases
        )
    }

    func testIntradayPeriodsOnlyOfferUnadjusted() {
        XCTAssertEqual(
            ChartCapabilityMatrix.supportedAdjustments(period: .min15, market: .sh, mode: .eastmoney),
            [.none]
        )
    }
}

// MARK: - Parser contracts (lots, timezone, five-day basis, adjustment)

final class ChartParserContractTests: XCTestCase {
    func testTencentMinuteRowsConvertAShareLotsAndUseExchangeTimezone() throws {
        let rows = [
            "0930 10.00 100 100000",
            "0931 10.20 150 153000",
        ]
        let points = TencentProvider.parseMinuteRows(
            rows,
            dateString: "20260803",
            market: .sh
        )
        XCTAssertEqual(points.count, 2)
        // Cumulative volume is in lots → per-minute shares = Δlots × 100
        XCTAssertEqual(points[0].volume, 10_000, accuracy: 1e-9)
        XCTAssertEqual(points[1].volume, 5_000, accuracy: 1e-9)
        // Average price uses amount / (lots × 100)
        XCTAssertEqual(points[0].avgPrice!, 10.0, accuracy: 1e-9)
        XCTAssertEqual(points[1].avgPrice!, 10.2, accuracy: 1e-6)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Market.sh.exchangeTimeZone
        let hour = calendar.component(.hour, from: points[0].time)
        let minute = calendar.component(.minute, from: points[0].time)
        XCTAssertEqual(hour, 9)
        XCTAssertEqual(minute, 30)
    }

    func testTencentFiveDayUsesEarliestDayPreviousCloseAsBasis() throws {
        // Earliest trading day prec is the five-day chart baseline, matching A-share
        // convention where the whole window is measured against its opening reference.
        let dayObjects: [[String: Any]] = [
            // newest first as returned by the live endpoint
            [
                "date": "20260805",
                "prec": "11.00",
                "data": ["0930 11.10 10 11100"],
            ],
            [
                "date": "20260804",
                "prec": "10.50",
                "data": ["0930 10.60 10 10600"],
            ],
            [
                "date": "20260801",
                "prec": "10.00",
                "data": ["0930 10.10 10 10100"],
            ],
        ]
        let chart = try TencentProvider.assembleFiveDayChart(
            dayObjects: dayObjects,
            market: .sh
        )
        XCTAssertEqual(chart.prevClose, 10.0, accuracy: 1e-9)
        XCTAssertEqual(chart.points.count, 3)
        XCTAssertEqual(try XCTUnwrap(chart.points.first).price, 10.10, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(chart.points.last).price, 11.10, accuracy: 1e-9)
    }

    func testTencentKLineBarsConvertAShareVolumeLotsAndKeepUSShares() throws {
        let aRows: [[Any]] = [
            ["2026-08-01", "10", "10.5", "11", "9.5", "1234"],
        ]
        let aBars = TencentProvider.parseBars(
            rows: aRows,
            security: SecurityID(market: .sh, code: "600000"),
            timeFormat: "yyyy-MM-dd"
        )
        XCTAssertEqual(aBars[0].volume, 123_400, accuracy: 1e-9)
        XCTAssertEqual(aBars[0].open, 10, accuracy: 1e-9)
        XCTAssertEqual(aBars[0].close, 10.5, accuracy: 1e-9)

        let usBars = TencentProvider.parseBars(
            rows: [["2026-08-01", "200", "201", "202", "199", "1000000"]],
            security: SecurityID(market: .us, code: "AAPL"),
            timeFormat: "yyyy-MM-dd"
        )
        XCTAssertEqual(usBars[0].volume, 1_000_000, accuracy: 1e-9)
    }

    func testYahooForwardAdjustScalesEntireBarByAdjCloseRatio() throws {
        let raw = KLineBar(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            open: 100, high: 110, low: 90, close: 100,
            volume: 1_000, amount: nil
        )
        let adjusted = YahooFinanceProvider.applyForwardAdjust(bar: raw, adjClose: 50)
        XCTAssertEqual(adjusted.open, 50, accuracy: 1e-9)
        XCTAssertEqual(adjusted.high, 55, accuracy: 1e-9)
        XCTAssertEqual(adjusted.low, 45, accuracy: 1e-9)
        XCTAssertEqual(adjusted.close, 50, accuracy: 1e-9)
        XCTAssertEqual(adjusted.volume, 1_000, accuracy: 1e-9)
    }

    func testYahooLockedModeRejectsBackwardAdjustAtProvider() async {
        let provider = YahooFinanceProvider()
        do {
            _ = try await provider.kline(
                for: SecurityID(market: .us, code: "AAPL"),
                period: .day,
                count: 5,
                adjust: .hfq
            )
            XCTFail("expected unsupported hfq")
        } catch let error as DataSourceError {
            guard case .unsupported(let capability, _) = error else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertTrue(capability.contains("后复权"))
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testNewYorkDSTAffectsUSMinuteTimestampsAcrossSeasons() throws {
        // Winter EST UTC-5, summer EDT UTC-4 — chart axes must use America/New_York.
        let winter = DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.us.exchangeTimeZone)
            .date(from: "20260115 0930")!
        let summer = DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.us.exchangeTimeZone)
            .date(from: "20260715 0930")!
        XCTAssertEqual(Market.us.exchangeTimeZone.secondsFromGMT(for: winter), -5 * 3600)
        XCTAssertEqual(Market.us.exchangeTimeZone.secondsFromGMT(for: summer), -4 * 3600)

        let winterPoints = TencentProvider.parseMinuteRows(
            ["0930 100 10"],
            dateString: "20260115",
            market: .us
        )
        let summerPoints = TencentProvider.parseMinuteRows(
            ["0930 100 10"],
            dateString: "20260715",
            market: .us
        )
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(utc.component(.hour, from: winterPoints[0].time), 14) // 09:30 EST = 14:30 UTC
        XCTAssertEqual(utc.component(.hour, from: summerPoints[0].time), 13) // 09:30 EDT = 13:30 UTC
    }

    func testIndexStyleSparseIntradayStillBuildsLayout() {
        // Sparse index points with a lunch gap (11:30 → 13:00).
        let points = [
            MinutePoint(
                time: DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.sh.exchangeTimeZone)
                    .date(from: "20260803 0930")!,
                price: 3000, avgPrice: nil, volume: 0
            ),
            MinutePoint(
                time: DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.sh.exchangeTimeZone)
                    .date(from: "20260803 1130")!,
                price: 3010, avgPrice: nil, volume: 0
            ),
            MinutePoint(
                time: DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.sh.exchangeTimeZone)
                    .date(from: "20260803 1300")!,
                price: 3005, avgPrice: nil, volume: 0
            ),
            MinutePoint(
                time: DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: Market.sh.exchangeTimeZone)
                    .date(from: "20260803 1500")!,
                price: 3020, avgPrice: nil, volume: 0
            ),
        ]
        let layout = MinuteChartLayout.compute(points: points, market: .sh)
        XCTAssertEqual(layout.days.count, 1)
        XCTAssertEqual(layout.slots.count, 4)
        XCTAssertGreaterThan(layout.totalSlots, layout.slots.last!)
    }
}
