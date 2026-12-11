import Foundation
import XCTest
@testable import Finance

final class LiveProviderContractTests: XCTestCase {
    private func requireLiveOptIn() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_LIVE_PROVIDER_TESTS"] == "1",
            "Opt-in public-network contract probe (enable via FinanceLiveTests scheme or RUN_LIVE_PROVIDER_TESTS=1)"
        )
    }

    func testTencentProviderNormalizesThreeMarketQuotesKlinesAndFiveDayChart() async throws {
        try requireLiveOptIn()

        let provider = TencentProvider()
        let ashare = SecurityID(market: .sz, code: "000001")
        let hongKong = SecurityID(market: .hk, code: "00700")
        let usEquity = SecurityID(market: .us, code: "AAPL")

        for (security, expectedCurrency) in [
            (ashare, "CNY"),
            (hongKong, "HKD"),
            (usEquity, "USD"),
        ] {
            let (quote, book) = try await provider.quoteDetail(for: security)
            XCTAssertEqual(quote.security, security)
            XCTAssertFalse(quote.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            let lastPrice = try XCTUnwrap(quote.lastPrice, "Missing live lastPrice for \(security.id)")
            XCTAssertTrue(lastPrice.isFinite && lastPrice > 0, "Invalid lastPrice \(lastPrice) for \(security.id)")
            XCTAssertEqual(quote.currencyCode, expectedCurrency)
            XCTAssertEqual(quote.observation?.source, .tencent)

            if security.market == .hk || security.market == .us {
                XCTAssertTrue(book == nil || book?.isEmpty == true, "HK/US must not fabricate free Level-2 depth")
            } else if let book, !book.isEmpty {
                for level in book.bids + book.asks {
                    XCTAssertTrue(level.price.isFinite && level.price > 0)
                    XCTAssertTrue(level.volume.isFinite && level.volume > 0)
                }
            }
        }

        let bars = try await provider.kline(for: ashare, period: .day, count: 60, adjust: .qfq)
        XCTAssertGreaterThanOrEqual(bars.count, 40)
        for index in bars.indices {
            let bar = bars[index]
            XCTAssertTrue(bar.open.isFinite && bar.open > 0)
            XCTAssertTrue(bar.close.isFinite && bar.close > 0)
            XCTAssertGreaterThanOrEqual(bar.high, max(bar.open, bar.close) - 1e-6)
            XCTAssertLessThanOrEqual(bar.low, min(bar.open, bar.close) + 1e-6)
            if index > 0 {
                XCTAssertGreaterThan(bar.date, bars[index - 1].date, "K-line dates must stay strictly ascending")
            }
        }

        let fiveDay = try await provider.minuteChart(for: ashare, days: 5)
        XCTAssertTrue(fiveDay.prevClose.isFinite && fiveDay.prevClose > 0)
        XCTAssertFalse(fiveDay.points.isEmpty)
        XCTAssertTrue(fiveDay.points.allSatisfy { $0.price.isFinite && $0.price > 0 })
    }

    func testEastmoneyCapabilitiesHonorProvenanceAndDiscontinuedNorthboundField() async throws {
        try requireLiveOptIn()

        let provider = EastmoneyProvider()

        let hsgt = try await provider.hsgtSummary()
        XCTAssertTrue(hsgt.northboundNetBuyDiscontinued)
        XCTAssertNil(hsgt.northNetBuy, "Discontinued northbound net-buy field must stay nil, never 0")
        XCTAssertEqual(hsgt.observation?.source, .eastmoney)

        let flashNews = try await provider.newsFeed(channel: .flash, count: 5)
        XCTAssertFalse(flashNews.isEmpty)
        XCTAssertTrue(flashNews.allSatisfy { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })

        let ashare = SecurityID(market: .sz, code: "000001")
        let profile = try await provider.profile(for: ashare)
        XCTAssertEqual(profile.source, .eastmoney)
        XCTAssertFalse((profile.name ?? "").isEmpty)
        let totalShares = try XCTUnwrap(profile.totalShares)
        XCTAssertTrue(totalShares.isFinite && totalShares > 0)

        let fundFlow = try await provider.fundFlow(for: ashare)
        XCTAssertEqual(fundFlow.source, .eastmoney)
        XCTAssertFalse(fundFlow.mainTrend.isEmpty)
        let mainNet = try XCTUnwrap(fundFlow.mainNet)
        XCTAssertTrue(mainNet.isFinite)
    }

    func testYahooFinanceProviderNormalizesUSEquityQuoteAndForwardAdjustedKlines() async throws {
        try requireLiveOptIn()

        let provider = YahooFinanceProvider()
        let apple = SecurityID(market: .us, code: "AAPL")

        do {
            let (quote, book) = try await provider.quoteDetail(for: apple)
            XCTAssertNil(book, "Yahoo Finance must not fabricate order-book depth")
            XCTAssertEqual(quote.security, apple)
            XCTAssertEqual(quote.currencyCode, "USD")
            XCTAssertEqual(quote.observation?.source, .yahoo)
            let lastPrice = try XCTUnwrap(quote.lastPrice)
            XCTAssertTrue(lastPrice.isFinite && lastPrice > 0)

            let bars = try await provider.kline(for: apple, period: .day, count: 30, adjust: .qfq)
            XCTAssertGreaterThanOrEqual(bars.count, 15)
            XCTAssertTrue(bars.allSatisfy { $0.close.isFinite && $0.close > 0 })
        } catch DataSourceError.badResponse(let message) where message.contains("429") {
            throw XCTSkip("Yahoo public endpoint returned HTTP 429 rate-limit from current IP")
        }
    }

    func testAutomaticResilientRepositoryRoutesThreeMarketsSearchAndAgentSnapshotGate() async throws {
        try requireLiveOptIn()

        let repository = ResilientMarketDataProvider(mode: .automatic)
        let targets = [
            SecurityID(market: .sz, code: "000001"),
            SecurityID(market: .hk, code: "00700"),
            SecurityID(market: .us, code: "AAPL"),
        ]

        let quotes = try await repository.quotes(for: targets)
        XCTAssertEqual(Set(quotes.map(\.security)), Set(targets))
        for quote in quotes {
            let price = try XCTUnwrap(quote.lastPrice, "Missing routed price for \(quote.security.id)")
            XCTAssertTrue(price.isFinite && price > 0)
            XCTAssertNotNil(quote.observation)
        }

        let searchResults = try await repository.search(keyword: "000001")
        XCTAssertTrue(
            searchResults.contains { $0.security == SecurityID(market: .sz, code: "000001") },
            "Live search for 000001 must resolve sz.000001"
        )

        let loadResult = try await AgentSnapshotLoader.load(
            security: SecurityID(market: .sz, code: "000001"),
            repository: repository,
            dataSourceKind: .automatic
        )
        switch loadResult {
        case .eligible(let snapshot, let closedBarCount, _):
            XCTAssertGreaterThanOrEqual(closedBarCount, AgentKlineQualityDiagnostics.minimumModelClosedBarCount)
            XCTAssertEqual(snapshot.closedBars.map(\.seq), Array(1...closedBarCount))
            XCTAssertTrue(snapshot.closedBars.allSatisfy { $0.close.isFinite && $0.close > 0 })
            XCTAssertFalse(snapshot.provenance.providerID.isEmpty)
        case .failed(let failure):
            XCTFail("Expected eligible live AnalysisSnapshot for sz.000001, got failure: \(failure)")
        }
    }
}
