import XCTest
@testable import Finance

final class CapitalFundamentalsTests: XCTestCase {
    func testConvertibleBondConvertValueAndPremiumUseFaceValue100Formula() {
        let convertValue = ConvertibleBondMath.convertValue(stockPrice: 12, convertPrice: 10)
        XCTAssertEqual(try XCTUnwrap(convertValue), 120, accuracy: 0.000_001)
        let premium = ConvertibleBondMath.premiumRate(bondPrice: 132, convertValue: 120)
        XCTAssertEqual(try XCTUnwrap(premium), 10, accuracy: 0.000_001)
    }

    func testConvertibleBondMathRejectsNonFiniteAndZeroConvertPrice() {
        XCTAssertNil(ConvertibleBondMath.convertValue(stockPrice: 10, convertPrice: 0))
        XCTAssertNil(ConvertibleBondMath.convertValue(stockPrice: .nan, convertPrice: 10))
        XCTAssertNil(ConvertibleBondMath.premiumRate(bondPrice: 100, convertValue: 0))
    }

    func testResolvedPremiumPrefersProviderThenLocalCalculation() {
        XCTAssertEqual(
            try XCTUnwrap(ConvertibleBondMath.resolvedPremiumRate(
                bondPrice: 110, stockPrice: 10, convertPrice: 8, providerPremium: 3.5)),
            3.5, accuracy: 0.000_001)
        XCTAssertEqual(
            try XCTUnwrap(ConvertibleBondMath.resolvedPremiumRate(
                bondPrice: 110, stockPrice: 10, convertPrice: 8, providerPremium: nil)),
            -12, accuracy: 0.000_001)
    }

    func testFinancialPeriodClassifierDistinguishesAnnualAndQuarterly() {
        XCTAssertEqual(FinancialPeriodClassifier.kind(from: "2024年报"), .annual)
        XCTAssertEqual(FinancialPeriodClassifier.kind(from: "2024一季报"), .quarterly)
        XCTAssertEqual(FinancialPeriodClassifier.kind(from: "2024中报"), .quarterly)
        XCTAssertEqual(FinancialPeriodClassifier.kind(from: nil), .other)
    }

    func testDividendPlanParserDistinguishesPerTenSharesAndPerShare() {
        XCTAssertEqual(DividendPlanParser.basisDescription(from: "每10股派3元"), "每十股")
        XCTAssertEqual(DividendPlanParser.basisDescription(from: "每股派0.3元"), "每股")
    }

    func testDeepF10AndFundFlowOnlyAvailableForAShares() {
        XCTAssertTrue(MarketExtendedCapability.stockFundFlow.isAvailable(on: .sh))
        XCTAssertFalse(MarketExtendedCapability.stockFundFlow.isAvailable(on: .hk))
        XCTAssertFalse(MarketExtendedCapability.deepF10.isAvailable(on: .us))
    }

    func testFundFlowFixtureNormalizesUnitsDirectionTimeAndSource() throws {
        let klines = [
            "2026-08-01 09:31,1000000.0,200000.0,300000.0,400000.0,600000.0",
            "2026-08-01 14:55,5123456.78,-123456.0,234567.0,890123.0,4233333.78",
        ]
        let receivedAt = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-01T07:00:00Z"))
        let flow = try EastmoneyCapitalParser.parseFundFlow(klines: klines, receivedAt: receivedAt)
        XCTAssertEqual(try XCTUnwrap(flow.mainNet), 5_123_456.78, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(flow.smallNet), -123_456.0, accuracy: 0.01)
        XCTAssertEqual(flow.unit, "元")
        XCTAssertEqual(flow.source, .eastmoney)
        XCTAssertEqual(flow.mainTrend.last?.time, "14:55")
        XCTAssertNotNil(flow.observedAt)
    }

    func testFundFlowRankingSortOrdersByMainNetRatioAndChange() {
        let items = [
            FundFlowRankItem(security: SecurityID(market: .sh, code: "600000"), name: "A", lastPrice: 10, changePercent: 1, mainNet: 100, mainNetRatio: 2),
            FundFlowRankItem(security: SecurityID(market: .sz, code: "000001"), name: "B", lastPrice: 11, changePercent: 5, mainNet: 300, mainNetRatio: 1),
            FundFlowRankItem(security: SecurityID(market: .sh, code: "601398"), name: "C", lastPrice: 9, changePercent: 3, mainNet: 200, mainNetRatio: 4),
        ]
        XCTAssertEqual(FundFlowRankSort.mainNetDesc.sorted(items).map(\.name), ["B", "C", "A"])
        XCTAssertEqual(FundFlowRankSort.mainRatioDesc.sorted(items).map(\.name), ["C", "A", "B"])
        XCTAssertEqual(FundFlowRankSort.changePercentDesc.sorted(items).map(\.name), ["B", "C", "A"])
    }

    func testDragonTigerFixtureDoesNotClaimBrokerDetails() {
        let items = EastmoneyCapitalParser.parseDragonTiger(rows: [[
            "SECURITY_CODE": "600000", "SECURITY_NAME_ABBR": "Sample Bank",
            "TRADE_DATE": "2026-08-01 00:00:00", "EXPLANATION": "日涨幅偏离值达7%",
            "BILLBOARD_NET_AMT": 12_000_000, "CHANGE_RATE": 7.2,
        ]])
        XCTAssertFalse(try XCTUnwrap(items.first).includesBrokerDetails)
        XCTAssertEqual(items.first?.tradeDate, "2026-08-01")
    }

    func testFinancialHistoryFixtureClassifiesPeriodsAndKeepsNulls() {
        let periods = EastmoneyCapitalParser.parseFinancialHistory(rows: [
            ["REPORT_DATE_NAME": "2024年报", "EPSJB": 1.2345, "PARENTNETPROFIT": 120000000],
            ["REPORT_DATE_NAME": "2024三季报", "EPSJB": 0.9, "PARENTNETPROFIT": NSNull()],
        ])
        XCTAssertEqual(periods[0].periodKind, .annual)
        XCTAssertEqual(periods[1].periodKind, .quarterly)
        XCTAssertNil(periods[1].netProfit)
    }

    func testHoldersAndDividendsFixtureFields() {
        let holders = EastmoneyCapitalParser.parseHolders(rows: [[
            "HOLDER_RANK": 1, "HOLDER_NAME": "Sample Fund", "HOLD_NUM": 1_000_000,
            "FREE_HOLDNUM_RATIO": 5.5, "HOLDNUM_CHANGE_NAME": "新进", "END_DATE": "2024-12-31 00:00:00",
        ]])
        XCTAssertEqual(holders.first?.endDate, "2024-12-31")
        let dividends = EastmoneyCapitalParser.parseDividends(rows: [[
            "IMPL_PLAN_PROFILE": "每10股派3元", "EX_DIVIDEND_DATE": "2025-06-10 00:00:00",
            "EQUITY_RECORD_DATE": "2025-06-09 00:00:00", "ASSIGN_PROGRESS": "实施",
        ]])
        XCTAssertEqual(dividends[0].basis, "每十股")
        XCTAssertEqual(dividends[0].status, "实施")
        XCTAssertEqual(dividends[0].recordDate, "2025-06-09")
    }

    func testConvertibleBondFixtureComputesMissingPremiumAndKeepsProviderValue() {
        let bonds = EastmoneyCapitalParser.parseConvertibleBonds(rows: [
            ["SECURITY_CODE": "113050", "SECURITY_NAME_ABBR": "Sample CB", "TRANSFER_PRICE": 10.0,
             "CURRENT_BOND_PRICE": 120.0, "CONVERT_STOCK_PRICE": 12.0, "TRANSFER_VALUE": 120.0, "TRANSFER_PREMIUM_RATIO": 0.0],
            ["SECURITY_CODE": "127000", "SECURITY_NAME_ABBR": "Local Calc CB", "TRANSFER_PRICE": 8.0,
             "CURRENT_BOND_PRICE": 110.0, "CONVERT_STOCK_PRICE": 10.0],
        ])
        XCTAssertEqual(try XCTUnwrap(bonds[0].convertValue), 120, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(bonds[1].convertValue), 125, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(bonds[1].premiumRate), -12, accuracy: 0.000_001)
    }

    func testAHComparisonFixtureExposesCurrenciesAndPremiumSource() {
        let pairs = EastmoneyCapitalParser.parseAHComparison(diff: [[
            "f12": "00700", "f14": "TENCENT-H", "f2": 360.0, "f3": 1.2,
            "f186": 320.0, "f187": 0.8, "f188": 12.5, "f191": "601988", "f192": 1, "f193": "Sample AH",
        ]])
        let pair = try! XCTUnwrap(pairs.first)
        XCTAssertEqual(pair.aCurrency, "CNY")
        XCTAssertEqual(pair.hCurrency, "HKD")
        XCTAssertEqual(try XCTUnwrap(pair.premiumRate), 12.5, accuracy: 0.000_001)
        XCTAssertTrue(try XCTUnwrap(pair.premiumSource).contains("东方财富"))
    }

    func testProfileFixtureIncludesMarketCapAndSource() {
        let profile = EastmoneyCapitalParser.parseProfile([
            "f58": "Sample Bank", "f127": "银行", "f189": 19991110,
            "f84": 29_352_000_000.0, "f116": 300_000_000_000.0, "f55": 1.23,
        ])
        XCTAssertEqual(profile.industry, "银行")
        XCTAssertEqual(profile.listingDate, "1999-11-10")
        XCTAssertEqual(profile.source, .eastmoney)
    }
}
