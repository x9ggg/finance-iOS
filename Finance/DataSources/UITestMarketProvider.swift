import Foundation

#if DEBUG
/// Deterministic public-contract fixture used only by UI automation; production builds cannot include it.
struct UITestMarketProvider: MarketDataProvider {
    let name = "UI Test Fixture"
    private let universe = [
        SearchResult(security: SecurityID(market: .sz, code: "000001"), name: "Ping An Bank", typeName: "A股"),
        SearchResult(security: SecurityID(market: .hk, code: "00700"), name: "Tencent", typeName: "港股"),
        SearchResult(security: SecurityID(market: .us, code: "AAPL"), name: "Apple", typeName: "美股"),
    ]

    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        securities.compactMap(makeQuote)
    }
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        guard let quote = makeQuote(security) else { throw DataSourceError.badResponse("fixture symbol") }
        let book = security.market == .sz
            ? OrderBook(
                bids: [.init(price: 10.1, volume: 1_000)],
                asks: [.init(price: 10.2, volume: 900)]
            )
            : nil
        return (quote, book)
    }
    func search(keyword: String) async throws -> [SearchResult] {
        let term = keyword.uppercased()
        return universe.filter {
            $0.name.uppercased().contains(term) || $0.security.code.contains(term)
        }
    }
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        let now = Date()
        let points = (0..<20).map {
            MinutePoint(
                time: now.addingTimeInterval(Double($0 - 20) * 60),
                price: 10 + Double($0) * 0.01,
                avgPrice: 10.05,
                volume: 1_000
            )
        }
        return MinuteChart(prevClose: 10, points: points, market: security.market)
    }
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        let now = Date()
        return (0..<min(count, 30)).map {
            let open = 10 + Double($0) * 0.02
            return KLineBar(
                date: now.addingTimeInterval(Double($0 - 30) * 86_400),
                open: open,
                high: open + 0.2,
                low: open - 0.1,
                close: open + 0.1,
                volume: 10_000,
                amount: 100_000
            )
        }
    }
    func tickTrades(for security: SecurityID) async throws -> [TickTrade] { [] }

    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        let seeds: [SecurityID]
        switch scope {
        case .shsz, .sh, .sz: seeds = [SecurityID(market: .sz, code: "000001")]
        case .hk: seeds = [SecurityID(market: .hk, code: "00700")]
        case .us: seeds = [SecurityID(market: .us, code: "AAPL")]
        }
        return seeds.prefix(count).compactMap(makeQuote)
    }
    func boards(kind: BoardKind) async throws -> [BoardItem] {
        [BoardItem(code: "BK0475", name: "Fixture Industry", changePercent: 2.5, totalMarketCap: 1e9, leaderName: "Ping An Bank", leaderChangePercent: 3.1)]
    }
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
        Array([makeQuote(SecurityID(market: .sz, code: "000001"))].compactMap{$0}.prefix(count))
    }
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        (0..<count).map { i in
            NewsItem(id: "n\(i)", title: security.map{"Fixture stock \($0.code) \(i)"} ?? "Fixture market headline \(i+1)", summary: "s", source: "Fixture Wire", publishedAt: Date(), url: URL(string: "https://example.com/\(i)"))
        }
    }
    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem] {
        (0..<count).map { i in
            NewsItem(id: "\(channel.rawValue)-\(i)", title: "\(channel.rawValue) fixture \(i+1)", summary: nil, source: "Fixture", publishedAt: Date(), url: URL(string: "https://example.com/\(i)"))
        }
    }
    func profile(for security: SecurityID) async throws -> StockProfile { StockProfile() }
    func ipoCalendar() async throws -> [IPOItem] { [] }
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] { [] }

    private func makeQuote(_ security: SecurityID) -> Quote? {
        let known = universe.contains(where: { $0.security == security })
            || MarketIndexCatalog.aShare.contains(security)
            || MarketIndexCatalog.hongKong.contains(security)
            || MarketIndexCatalog.unitedStates.contains(security)
        guard known else { return nil }
        var quote = Quote(
            security: security,
            name: universe.first(where: { $0.security == security })?.name ?? security.code
        )
        quote.lastPrice = security.market == .hk ? 550 : (security.market == .us ? 200 : 10.2)
        quote.prevClose = security.market == .hk ? 545 : (security.market == .us ? 198 : 10)
        quote.open = quote.prevClose
        quote.high = quote.lastPrice.map { $0 + 1 }
        quote.low = quote.prevClose.map { max(0.01, $0 - 1) }
        quote.volume = 1_000_000
        quote.amount = 10_000_000
        quote.observation = SourceObservation.make(
            source: security.market == .us ? .yahoo : .tencent,
            observedAt: Date(),
            receivedAt: Date(),
            delay: security.market == .us ? .delayed(minutes: 15) : .bestEffort,
            market: security.market
        )
        return quote
    }
}
#endif
