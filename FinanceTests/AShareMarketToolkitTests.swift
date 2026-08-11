import XCTest
@testable import Finance

/// Ticket 07 — A 股市场工具契约：盘口、逐笔、涨跌统计、股池、新股、沪深港通。
final class AShareMarketToolkitTests: XCTestCase {

    func testEastmoneyOrderBookConvertsLotsToSharesAndKeepsLevelOrder() throws {
        let detail: [String: Any] = [
            "f39": 10.26, "f40": 12,
            "f37": 10.27, "f38": 20,
            "f35": 10.28, "f36": 30,
            "f33": 10.29, "f34": 40,
            "f31": 10.30, "f32": 50,
            "f19": 10.25, "f20": 11,
            "f17": 10.24, "f18": 21,
            "f15": 10.23, "f16": 31,
            "f13": 10.22, "f14": 41,
            "f11": 10.21, "f12": 51,
        ]
        let book = try XCTUnwrap(EastmoneyProvider.parseOrderBook(detail, market: .sh))
        XCTAssertEqual(book.asks.count, 5)
        XCTAssertEqual(book.bids.count, 5)
        XCTAssertEqual(book.asks[0].price, 10.26, accuracy: 0.000_001)
        XCTAssertEqual(book.asks[0].volume, 1_200, accuracy: 0.000_001)
        XCTAssertEqual(book.asks[4].price, 10.30, accuracy: 0.000_001)
        XCTAssertEqual(book.bids[0].volume, 1_100, accuracy: 0.000_001)
        XCTAssertEqual(book.observation?.source, .eastmoney)
    }

    func testEastmoneyOrderBookDropsZeroPlaceholdersAndRejectsHKUS() throws {
        let sparse: [String: Any] = [
            "f39": 10.0, "f40": 5,
            "f37": 0, "f38": 0,
            "f19": 9.9, "f20": 8,
            "f17": "-", "f18": NSNull(),
        ]
        let book = try XCTUnwrap(EastmoneyProvider.parseOrderBook(sparse, market: .sz))
        XCTAssertEqual(book.asks.count, 1)
        XCTAssertEqual(book.bids.count, 1)
        XCTAssertNil(EastmoneyProvider.parseOrderBook(sparse, market: .hk))
        XCTAssertNil(EastmoneyProvider.parseOrderBook(sparse, market: .us))
    }

    func testTencentOrderBookConvertsLotsAndOmitsEmptyHKDepth() throws {
        var values = [String](repeating: "", count: 50)
        values[1] = "浦发银行"
        values[3] = "10.25"
        values[4] = "10.00"
        values[5] = "10.10"
        values[9] = "10.24"; values[10] = "15"
        values[11] = "10.23"; values[12] = "25"
        values[19] = "10.26"; values[20] = "18"
        values[21] = "10.27"; values[22] = "28"
        values[30] = "20260803100000"
        values[33] = "10.30"
        values[34] = "10.00"
        let fields = TencentSnapshotFields(values: values)
        let book = try XCTUnwrap(TencentProvider.parseOrderBook(fields: fields, market: .sh))
        XCTAssertEqual(book.bids[0].volume, 1_500, accuracy: 0.000_001)
        XCTAssertEqual(book.asks[0].volume, 1_800, accuracy: 0.000_001)
        XCTAssertEqual(book.observation?.source, .tencent)

        var hk = values
        hk[10] = "0"; hk[12] = "0"; hk[20] = "0"; hk[22] = "0"
        XCTAssertNil(TencentProvider.parseOrderBook(
            fields: TencentSnapshotFields(values: hk),
            market: .hk
        ))
    }

    func testSinaOrderBookKeepsShareUnitsAndSource() throws {
        var parts = [String](repeating: "0", count: 30)
        parts[10] = "1200"; parts[11] = "10.25"
        parts[12] = "800"; parts[13] = "10.24"
        parts[20] = "900"; parts[21] = "10.26"
        parts[22] = "0"; parts[23] = "10.27"
        let book = try XCTUnwrap(EastmoneyProvider.parseSinaOrderBookFields(parts, market: .sh))
        XCTAssertEqual(book.bids[0].volume, 1_200, accuracy: 0.000_001)
        XCTAssertEqual(book.asks.count, 1)
        XCTAssertEqual(book.observation?.source, .sina)
    }

    func testTickTradeDirectionPriceVolumeAndNewestFirst() throws {
        let details = [
            "09:30:01,10.20,3,1,2",
            "09:30:02,10.21,5,1,1",
            "09:30:03,10.22,2,1,4",
            "bad-line",
            "09:30:04,-1,1,1,2",
        ]
        let trades = try EastmoneyProvider.parseTickTrades(details: details, market: .sz)
        XCTAssertEqual(trades.count, 3)
        XCTAssertEqual(trades[0].time, "09:30:03")
        XCTAssertEqual(trades[0].direction, .neutral)
        XCTAssertEqual(trades[1].direction, .sell)
        XCTAssertEqual(trades[2].direction, .buy)
        XCTAssertEqual(trades[2].volume, 3, accuracy: 0.000_001)
        XCTAssertThrowsError(try EastmoneyProvider.parseTickTrades(details: details, market: .hk))
        XCTAssertThrowsError(try EastmoneyProvider.parseTickTrades(details: details, market: .us))
    }

    func testMarketBreadthAggregationAndMethodology() throws {
        let rows: [[String: Any]] = [
            ["f12": "600000", "f3": 2.5],
            ["f12": "600001", "f3": -1.2],
            ["f12": "600002", "f3": 0],
            ["f12": "600003", "f3": 9.95],
            ["f12": "600004", "f3": -10.0],
            ["f12": "300001", "f3": 20.0],
            ["f12": "600005"],
            ["f12": "600006", "f3": "-"],
        ]
        let breadth = EastmoneyProvider.aggregateMarketBreadth(rows: rows)
        XCTAssertEqual(breadth.riseCount, 3)
        XCTAssertEqual(breadth.fallCount, 2)
        XCTAssertEqual(breadth.flatCount, 1)
        XCTAssertEqual(breadth.limitUpCount, 2)
        XCTAssertEqual(breadth.limitDownCount, 1)
        XCTAssertEqual(breadth.buckets.reduce(0, +), 6)
        XCTAssertTrue(try XCTUnwrap(breadth.methodologyNote).contains("6"))
        XCTAssertEqual(breadth.observation?.source, .eastmoney)
    }

    func testStockPoolParsesPriceSealTimeStreakAndEmptyPool() throws {
        let pool: [[String: Any]] = [
            [
                "c": "600000", "n": "浦发银行", "m": 1,
                "p": 10_250, "zdp": 10.02, "fund": 1.2e8,
                "fbt": 93012, "zbc": 2, "lbc": 3, "hybk": "银行",
            ],
            [
                "c": 1, "n": "平安银行", "m": 0,
                "p": 12_000, "zdp": 9.98, "lbt": 145500, "oc": 1, "days": 2,
            ],
            ["c": "000002", "n": ""],
            ["c": "000003"],
        ]
        let items = EastmoneyProvider.parseStockPoolItems(pool)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].security.id, "sh.600000")
        XCTAssertEqual(try XCTUnwrap(items[0].lastPrice), 10.25, accuracy: 0.000_001)
        XCTAssertEqual(items[0].firstSealTime, "09:30:12")
        XCTAssertEqual(items[0].breakCount, 2)
        XCTAssertEqual(items[0].streak, 3)
        XCTAssertEqual(items[0].industry, "银行")
        XCTAssertEqual(items[1].security.id, "sz.000001")
        XCTAssertEqual(items[1].firstSealTime, "14:55:00")
        XCTAssertTrue(EastmoneyProvider.parseStockPoolItems([]).isEmpty)
    }

    func testIPOCalendarParsesFieldsPlaceholdersAndSource() throws {
        let rows: [[String: Any]] = [
            [
                "SECURITY_NAME": "示例股份",
                "APPLY_CODE": "732001",
                "SECURITY_CODE": "603001",
                "TRADE_MARKET": "沪市主板",
                "ISSUE_PRICE": 12.5,
                "AFTER_ISSUE_PE": 18.2,
                "APPLY_DATE": "2026-08-01 00:00:00",
                "LISTING_DATE": "2026-08-10 00:00:00",
                "ONLINE_ISSUE_LWR": 0.0123,
                "LD_CLOSE_CHANGE": 44.0,
            ],
            [
                "SECURITY_NAME": "待定价",
                "APPLY_CODE": "732002",
                "ISSUE_PRICE": "-",
                "AFTER_ISSUE_PE": NSNull(),
                "APPLY_DATE": "2026-08-02",
            ],
            ["SECURITY_NAME": ""],
        ]
        let items = EastmoneyProvider.parseIPOCalendarRows(rows)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].code, "732001")
        XCTAssertEqual(items[0].applyDate, "2026-08-01")
        XCTAssertEqual(try XCTUnwrap(items[0].issuePrice), 12.5, accuracy: 0.000_001)
        XCTAssertNil(items[1].issuePrice)
        XCTAssertEqual(items[0].observation?.source, .eastmoney)
    }

    func testHSGTSummaryUsesPublicFieldsAndKeepsNorthNetBuyUnavailable() throws {
        let payload: [String: Any] = [
            "hk2sh": [
                "date2": "2026-08-03",
                "buySellAmt": 100.0,
                "netBuyAmt": 999.0,
            ],
            "hk2sz": [
                "buySellAmt": 50.0,
                "netBuyAmt": 888.0,
            ],
            "sh2hk": [
                "netBuyAmt": 10.0,
                "buyAmt": 30.0,
                "sellAmt": 20.0,
                "allNetAmtIn": 1_000_000.0,
            ],
            "sz2hk": [
                "netBuyAmt": 5.0,
                "buyAmt": 15.0,
                "sellAmt": 10.0,
                "allNetAmtIn": 500_000.0,
            ],
        ]
        let summary = EastmoneyProvider.parseHSGTSummary(payload)
        XCTAssertEqual(summary.date, "2026-08-03")
        XCTAssertEqual(try XCTUnwrap(summary.northTradeAmount), 1_500_000, accuracy: 0.001)
        XCTAssertNil(summary.northNetBuy)
        XCTAssertTrue(summary.northboundNetBuyDiscontinued)
        XCTAssertEqual(try XCTUnwrap(summary.southNetBuy), 150_000, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(summary.southAccumulated), 1_500_000_000, accuracy: 0.001)
        XCTAssertEqual(summary.observation?.source, .eastmoney)
    }
}
