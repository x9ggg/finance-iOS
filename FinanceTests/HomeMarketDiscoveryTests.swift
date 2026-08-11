import XCTest
@testable import Finance

final class MarketIndexCatalogContractTests: XCTestCase {
    func testThreeMarketMajorIndicesUseCanonicalProviderSymbolsAndExchangeTimeZones() throws {
        let shanghai = try XCTUnwrap(MarketIndexCatalog.aShare.first)
        let hsi = try XCTUnwrap(MarketIndexCatalog.hongKong.first)
        let dow = try XCTUnwrap(MarketIndexCatalog.unitedStates.first)

        let shSymbols = MarketIndexCatalog.providerSymbols(for: shanghai)
        XCTAssertEqual(shSymbols.eastmoney, "1.000001")
        XCTAssertEqual(shSymbols.tencent, "sh000001")
        XCTAssertEqual(shSymbols.yahoo, "000001.SS")
        XCTAssertEqual(shSymbols.timeZone.identifier, "Asia/Shanghai")

        let hkSymbols = MarketIndexCatalog.providerSymbols(for: hsi)
        XCTAssertEqual(hkSymbols.eastmoney, "100.HSI")
        XCTAssertEqual(hkSymbols.tencent, "hkHSI")
        XCTAssertEqual(hkSymbols.yahoo, "^HSI")
        XCTAssertEqual(hkSymbols.timeZone.identifier, "Asia/Hong_Kong")

        let usSymbols = MarketIndexCatalog.providerSymbols(for: dow)
        XCTAssertEqual(usSymbols.eastmoney, "100.DJIA")
        XCTAssertEqual(usSymbols.tencent, "usDJI")
        XCTAssertEqual(usSymbols.yahoo, "^DJI")
        XCTAssertEqual(usSymbols.timeZone.identifier, "America/New_York")
    }

    func testRankingScopeMapsToCatalogLists() {
        XCTAssertEqual(MarketIndexCatalog.indices(for: .shsz), MarketIndexCatalog.aShare)
        XCTAssertEqual(MarketIndexCatalog.indices(for: .hk), MarketIndexCatalog.hongKong)
        XCTAssertEqual(MarketIndexCatalog.indices(for: .us), MarketIndexCatalog.unitedStates)
    }
}

final class DiscoveryParserContractTests: XCTestCase {
    func testRankingSortFieldsCoverGainChangeVolumeAmountAndTurnover() {
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .gainers).field, "f3")
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .gainers).ascending, false)
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .losers).ascending, true)
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .changeAmount).field, "f4")
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .volume).field, "f5")
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .amount).field, "f6")
        XCTAssertEqual(EastmoneyDiscoverySupport.rankingSort(for: .turnover).field, "f8")
        XCTAssertEqual(RankingType.marketDiscoveryCases.count, 6)
    }

    func testListQuoteFixtureNormalizesAShareLotsAndObservation() throws {
        let quote = try XCTUnwrap(EastmoneyProvider.parseListQuote([
            "f12": "600000", "f13": 1, "f14": "浦发银行",
            "f2": 10.25, "f3": 2.5, "f4": 0.25, "f5": 1234, "f6": 98_760_000,
            "f7": 3.1, "f8": 0.8, "f17": 10.0, "f18": 10.0, "f15": 10.5, "f16": 9.9,
        ]))
        XCTAssertEqual(quote.security, SecurityID(market: .sh, code: "600000"))
        XCTAssertEqual(quote.volume, 123_400)
        XCTAssertEqual(quote.amount, 98_760_000)
        XCTAssertEqual(quote.observation?.source, .eastmoney)
        XCTAssertEqual(quote.currencyCode, "CNY")
    }

    func testBoardFixtureKeepsLeaderAndChangePercent() throws {
        let board = try XCTUnwrap(EastmoneyDiscoverySupport.parseBoardItem([
            "f12": "BK0475", "f14": "银行", "f3": 1.25, "f20": 9_000_000_000,
            "f128": "浦发银行", "f136": 2.5,
        ]))
        XCTAssertEqual(board.code, "BK0475")
        XCTAssertEqual(board.leaderName, "浦发银行")
        XCTAssertEqual(board.changePercent, 1.25)
    }

    func testColumnNewsFixtureKeepsSourceTimeAndURL() throws {
        let items = EastmoneyDiscoverySupport.parseColumnNews([
            [
                "code": "n1", "title": "市场要闻", "summary": "摘要",
                "mediaName": "证券时报", "showTime": "2026-08-03 10:00:00",
                "uniqueUrl": "https://example.com/n1",
            ],
        ])
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.source, "证券时报")
        XCTAssertEqual(item.url?.absoluteString, "https://example.com/n1")
        XCTAssertNotNil(item.publishedAt)
    }

    func testFlashAndStockNewsFixturesSurfaceBodyLinks() throws {
        let flash = try XCTUnwrap(EastmoneyDiscoverySupport.parseFlashNews([
            ["code": "202608031000000001", "title": "快讯标题", "summary": "快讯正文",
             "showTime": "2026-08-03 10:05:00"],
        ]).first)
        XCTAssertEqual(flash.source, "东方财富快讯")
        XCTAssertEqual(flash.url?.host, "finance.eastmoney.com")

        let stock = try XCTUnwrap(EastmoneyDiscoverySupport.parseStockNews([
            ["code": "s1", "title": "个股新闻", "content": "正文摘要", "mediaName": "财联社",
             "date": "2026-08-03 09:30:00", "url": "https://example.com/stock/s1"],
        ]).first)
        XCTAssertEqual(stock.source, "财联社")
        XCTAssertEqual(stock.url?.absoluteString, "https://example.com/stock/s1")
    }

    func testYahooAndTencentDeclareUnsupportedRankingBoardsAndGlobalNews() async {
        do {
            _ = try await YahooFinanceProvider().ranking(type: .gainers, scope: .shsz, count: 10)
            XCTFail("Yahoo ranking should be unsupported")
        } catch let error as DataSourceError {
            guard case .unsupported = error else { return XCTFail("\(error)") }
        } catch { XCTFail("\(error)") }

        do {
            _ = try await TencentProvider().boards(kind: .industry)
            XCTFail("Tencent boards should be unsupported")
        } catch let error as DataSourceError {
            guard case .unsupported = error else { return XCTFail("\(error)") }
        } catch { XCTFail("\(error)") }

        do {
            _ = try await YahooFinanceProvider().news(for: nil, count: 5)
            XCTFail("Yahoo global news should be unsupported")
        } catch let error as DataSourceError {
            guard case .unsupported = error else { return XCTFail("\(error)") }
        } catch { XCTFail("\(error)") }
    }
}

private actor DelayBox {
    private(set) var hangNews = true
    func releaseNews() { hangNews = false }
    func shouldHang() -> Bool { hangNews }
}

private struct DiscoveryFixtureProvider: MarketDataProvider {
    let name = "Discovery Fixture"
    let delayBox: DelayBox
    let newsItems: [NewsItem]
    let indexQuotes: [Quote]
    let watchlistQuotes: [Quote]
    var newsShouldFail = false
    var hangNews = false

    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        let pool = indexQuotes + watchlistQuotes
        return securities.compactMap { id in pool.first(where: { $0.security == id }) }
    }
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        throw DataSourceError.unsupported(capability: "detail", provider: name)
    }
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        throw DataSourceError.unsupported(capability: "minute", provider: name)
    }
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        throw DataSourceError.unsupported(capability: "kline", provider: name)
    }
    func tickTrades(for security: SecurityID) async throws -> [TickTrade] { [] }
    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] { [] }
    func boards(kind: BoardKind) async throws -> [BoardItem] { [] }
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] { [] }
    func search(keyword: String) async throws -> [SearchResult] { [] }
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        if hangNews {
            while await delayBox.shouldHang() {
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        if newsShouldFail {
            throw DataSourceError.unsupported(capability: "全局财经要闻", provider: name)
        }
        return Array(newsItems.prefix(count))
    }
    func profile(for security: SecurityID) async throws -> StockProfile { StockProfile() }
    func ipoCalendar() async throws -> [IPOItem] { [] }
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] { [] }
    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem] {
        (0..<count).map { index in
            NewsItem(
                id: "\(channel.rawValue)-\(index)",
                title: "\(channel.rawValue) \(index)",
                summary: nil, source: "Fixture", publishedAt: Date(),
                url: URL(string: "https://example.com/\(index)")
            )
        }
    }
}

@MainActor
final class HomeDiscoveryLoaderTests: XCTestCase {
    func testProgressiveLoadPublishesIndicesBeforeSlowNewsFinishes() async throws {
        let delayBox = DelayBox()
        let index = SecurityID(market: .sh, code: "000001")
        let watch = SecurityID(market: .sz, code: "000001")
        var indexQuote = Quote(security: index, name: "上证指数")
        indexQuote.lastPrice = 3000
        indexQuote.prevClose = 2990
        indexQuote.observation = SourceObservation.make(
            source: .tencent, observedAt: Date(), receivedAt: Date(),
            delay: .bestEffort, market: .sh
        )
        var watchQuote = Quote(security: watch, name: "平安银行")
        watchQuote.lastPrice = 10.2
        watchQuote.prevClose = 10
        let provider = DiscoveryFixtureProvider(
            delayBox: delayBox,
            newsItems: [NewsItem(id: "n1", title: "慢资讯", summary: nil, source: "Fixture", publishedAt: Date(), url: nil)],
            indexQuotes: [indexQuote],
            watchlistQuotes: [watchQuote],
            hangNews: true
        )
        let loader = HomeDiscoveryLoader()
        let task = Task {
            await loader.reload(provider: provider, indexSecurities: [index], watchlistSecurities: [watch])
        }
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            if loader.indices.value != nil, loader.watchlistSummary.value != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(loader.indices.value?.first?.name, "上证指数")
        XCTAssertEqual(loader.watchlistSummary.value?.first?.security, watch)
        XCTAssertNil(loader.headlines.value, "Slow news must not gate other home sections")
        await delayBox.releaseNews()
        await task.value
        XCTAssertEqual(loader.headlines.value?.first?.title, "慢资讯")
        XCTAssertEqual(loader.provenanceSource, .tencent)
    }

    func testNewsFailureDoesNotClearAlreadyLoadedIndices() async {
        let index = SecurityID(market: .sh, code: "000001")
        var indexQuote = Quote(security: index, name: "上证指数")
        indexQuote.lastPrice = 3000
        indexQuote.prevClose = 2990
        let provider = DiscoveryFixtureProvider(
            delayBox: DelayBox(), newsItems: [], indexQuotes: [indexQuote],
            watchlistQuotes: [], newsShouldFail: true
        )
        let loader = HomeDiscoveryLoader()
        await loader.reload(provider: provider, indexSecurities: [index], watchlistSecurities: [])
        XCTAssertEqual(loader.indices.value?.count, 1)
        XCTAssertNotNil(loader.headlines.error)
    }
}

@MainActor
final class NewsChannelSessionTests: XCTestCase {
    func testLateChannelResponseDoesNotOverwriteCurrentChannel() async {
        let session = NewsChannelSession(pageSize: 5)
        let provider = DiscoveryFixtureProvider(
            delayBox: DelayBox(), newsItems: [], indexQuotes: [], watchlistQuotes: []
        )
        await session.select(channel: .headline, provider: provider)
        XCTAssertEqual(session.channel, .headline)
        XCTAssertFalse(session.items.isEmpty)
        let staleID = session.currentRequestID
        await session.select(channel: .flash, provider: provider)
        let flashIDs = session.items.map(\.id)
        session.applyIfCurrent(
            channel: .headline, requestID: staleID,
            items: [NewsItem(id: "stale", title: "旧频道", summary: nil, source: nil, publishedAt: nil, url: nil)]
        )
        XCTAssertEqual(session.items.map(\.id), flashIDs)
        XCTAssertFalse(session.items.contains(where: { $0.id == "stale" }))
    }

    func testLoadMoreAppendsNextPageWithoutDuplicates() async {
        let session = NewsChannelSession(pageSize: 3)
        let provider = DiscoveryFixtureProvider(
            delayBox: DelayBox(), newsItems: [], indexQuotes: [], watchlistQuotes: []
        )
        await session.reload(provider: provider)
        XCTAssertEqual(session.items.count, 3)
        await session.loadMore(provider: provider)
        XCTAssertEqual(session.items.count, 6)
        XCTAssertEqual(Set(session.items.map(\.id)).count, 6)
        XCTAssertEqual(session.page, 2)
    }
}

final class DiscoveryRoutingContractTests: XCTestCase {
    func testAutomaticModeFallsBackToEastmoneyForRankingWhenPrimaryLacksCapability() async throws {
        let resilient = ResilientMarketDataProvider(
            mode: .automatic,
            eastmoney: RankingOnlyEastmoneyStub(),
            tencent: UnsupportedDiscoveryStub(name: "腾讯"),
            yahoo: UnsupportedDiscoveryStub(name: "Yahoo")
        )
        let ranking = try await resilient.ranking(type: .gainers, scope: .shsz, count: 1)
        XCTAssertEqual(ranking.first?.security, SecurityID(market: .sh, code: "600000"))
        XCTAssertEqual(ranking.first?.observation?.source, .eastmoney)
    }

    func testLockedYahooSurfaceUnsupportedRankingWithoutSilentFallback() async {
        let resilient = ResilientMarketDataProvider(
            mode: .yahoo,
            eastmoney: RankingOnlyEastmoneyStub(),
            tencent: UnsupportedDiscoveryStub(name: "腾讯"),
            yahoo: UnsupportedDiscoveryStub(name: "Yahoo")
        )
        do {
            _ = try await resilient.ranking(type: .gainers, scope: .us, count: 5)
            XCTFail("Locked Yahoo must not fall back for ranking")
        } catch let error as DataSourceError {
            guard case .unsupported = error else { return XCTFail("\(error)") }
        } catch { XCTFail("\(error)") }
    }
}

private struct UnsupportedDiscoveryStub: MarketDataProvider {
    let name: String
    func quotes(for securities: [SecurityID]) async throws -> [Quote] { [] }
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        throw DataSourceError.unsupported(capability: "快照", provider: name)
    }
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        throw DataSourceError.unsupported(capability: "分时", provider: name)
    }
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        throw DataSourceError.unsupported(capability: "K线", provider: name)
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

private struct RankingOnlyEastmoneyStub: MarketDataProvider {
    let name = "东方财富"
    func quotes(for securities: [SecurityID]) async throws -> [Quote] { [] }
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        throw DataSourceError.unsupported(capability: "快照", provider: name)
    }
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        throw DataSourceError.unsupported(capability: "分时", provider: name)
    }
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        throw DataSourceError.unsupported(capability: "K线", provider: name)
    }
    func tickTrades(for security: SecurityID) async throws -> [TickTrade] { [] }
    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        var quote = Quote(security: SecurityID(market: .sh, code: "600000"), name: "浦发银行")
        quote.lastPrice = 10
        quote.prevClose = 9.5
        quote.observation = SourceObservation.make(
            source: .eastmoney, observedAt: Date(), receivedAt: Date(),
            delay: .delayed(minutes: nil), market: .sh
        )
        return [quote]
    }
    func boards(kind: BoardKind) async throws -> [BoardItem] { [] }
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] { [] }
    func search(keyword: String) async throws -> [SearchResult] { [] }
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] { [] }
    func profile(for security: SecurityID) async throws -> StockProfile { StockProfile() }
    func ipoCalendar() async throws -> [IPOItem] { [] }
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] { [] }
}
