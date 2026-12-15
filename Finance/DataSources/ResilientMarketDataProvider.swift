import Foundation

// MARK: - 应用级弹性数据源

/// 页面只依赖这一数据源：快照/搜索走三市场健康路由，其余能力按来源锁定或能力优先级
/// 调用。每次尝试最多 2 秒，自动模式允许回退；手动锁源绝不偷偷混用其它来源。
final class ResilientMarketDataProvider: MarketDataProvider, Sendable {
    let name: String
    let cacheIdentity: String
    private let mode: DataSourceKind
    private let providers: [MarketDataSource: MarketDataProvider]
    private let snapshotRouter: MarketSnapshotRouter

    init(
        mode: DataSourceKind,
        eastmoney: MarketDataProvider = EastmoneyProvider(),
        tencent: MarketDataProvider = TencentProvider(),
        yahoo: MarketDataProvider = YahooFinanceProvider()
    ) {
        self.mode = mode
        self.name = mode == .automatic ? "自动路由" : "\(mode.rawValue)（锁定）"
        self.cacheIdentity = "router.\(mode.rawValue)"
        let providers: [MarketDataSource: MarketDataProvider] = [
            .eastmoney: eastmoney,
            .tencent: tencent,
            .yahoo: yahoo,
        ]
        self.providers = providers
        self.snapshotRouter = MarketSnapshotRouter(
            endpoints: [
                .eastmoney: MarketSnapshotEndpoint(source: .eastmoney, provider: eastmoney),
                .tencent: MarketSnapshotEndpoint(source: .tencent, provider: tencent),
                .yahoo: MarketSnapshotEndpoint(source: .yahoo, provider: yahoo),
            ],
            mode: mode
        )
    }

    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        try await snapshotRouter.quotes(for: securities)
    }

    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        try await snapshotRouter.quoteDetail(for: security)
    }

    func search(keyword: String) async throws -> [SearchResult] {
        try await snapshotRouter.search(keyword: keyword)
    }

    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        try await run(for: security, capability: days > 1 ? "五日分时" : "分时走势") {
            let chart = try await $0.minuteChart(for: security, days: days)
            let points = ChartSeriesSanitizer.sanitizeMinutePoints(chart.points)
            guard chart.market == security.market, !points.isEmpty else {
                throw DataSourceError.badResponse("分时数据为空、市场不匹配或价格越界")
            }
            return MinuteChart(prevClose: chart.prevClose, points: points, market: chart.market)
        }
    }

    func kline(
        for security: SecurityID,
        period: KLinePeriod,
        count: Int,
        adjust: KLineAdjust
    ) async throws -> [KLineBar] {
        try await run(for: security, capability: "K线") { provider in
            let bars = ChartSeriesSanitizer.sanitizeBars(
                try await provider.kline(
                    for: security,
                    period: period,
                    count: count,
                    adjust: adjust
                )
            )
            guard !bars.isEmpty else {
                throw DataSourceError.badResponse("K线为空或 OHLC 越界")
            }
            return bars.sorted { $0.date < $1.date }
        }
    }

    func tickTrades(for security: SecurityID) async throws -> [TickTrade] {
        try await run(for: security, capability: "逐笔成交") {
            try await $0.tickTrades(for: security)
        }
    }

    func profile(for security: SecurityID) async throws -> StockProfile {
        try await run(for: security, capability: "公司概况") {
            try await $0.profile(for: security)
        }
    }

    func fundFlow(for security: SecurityID) async throws -> FundFlowToday {
        try await run(for: security, capability: "个股资金流") {
            try await $0.fundFlow(for: security)
        }
    }

    func topHolders(for security: SecurityID) async throws -> [HolderItem] {
        try await run(for: security, capability: "十大流通股东") {
            try await $0.topHolders(for: security)
        }
    }

    func dividends(for security: SecurityID) async throws -> [DividendItem] {
        try await run(for: security, capability: "分红送配") {
            try await $0.dividends(for: security)
        }
    }

    func financialHistory(for security: SecurityID) async throws -> [FinancialPeriodItem] {
        try await run(for: security, capability: "财务指标") {
            try await $0.financialHistory(for: security)
        }
    }

    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        if let security {
            return try await run(for: security, capability: "个股资讯") {
                try await $0.news(for: security, count: count)
            }
        }
        return try await runGlobal(capability: "财经要闻") {
            try await $0.news(for: nil, count: count)
        }
    }

    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        try await runGlobal(capability: "排行榜") {
            try await $0.ranking(type: type, scope: scope, count: count)
        }
    }
    func boards(kind: BoardKind) async throws -> [BoardItem] {
        try await runGlobal(capability: "板块") { try await $0.boards(kind: kind) }
    }
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
        try await runGlobal(capability: "板块成分") {
            try await $0.boardStocks(boardCode: boardCode, count: count)
        }
    }
    func ipoCalendar() async throws -> [IPOItem] {
        try await runGlobal(capability: "新股日历") { try await $0.ipoCalendar() }
    }
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
        try await runGlobal(capability: "股池") { try await $0.stockPool(kind: kind) }
    }
    func marketBreadth() async throws -> MarketBreadth {
        try await runGlobal(capability: "涨跌统计") { try await $0.marketBreadth() }
    }
    func fundFlowRanking(count: Int) async throws -> [FundFlowRankItem] {
        try await runGlobal(capability: "资金流排行") { try await $0.fundFlowRanking(count: count) }
    }
    func dragonTiger(count: Int) async throws -> [DragonTigerItem] {
        try await runGlobal(capability: "龙虎榜") { try await $0.dragonTiger(count: count) }
    }
    func convertibleBonds(count: Int) async throws -> [ConvertibleBond] {
        try await runGlobal(capability: "可转债") { try await $0.convertibleBonds(count: count) }
    }
    func ahComparison(count: Int) async throws -> [AHPair] {
        try await runGlobal(capability: "AH比价") { try await $0.ahComparison(count: count) }
    }
    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem] {
        try await runGlobal(capability: "资讯频道") {
            try await $0.newsFeed(channel: channel, count: count)
        }
    }
    func hsgtSummary() async throws -> HSGTSummary {
        try await runGlobal(capability: "沪深港通") { try await $0.hsgtSummary() }
    }

    private func run<T: Sendable>(
        for security: SecurityID,
        capability: String,
        operation: @escaping @Sendable (MarketDataProvider) async throws -> T
    ) async throws -> T {
        try await runCandidates(
            sources(for: security.market),
            capability: capability,
            operation: operation
        )
    }

    private func runGlobal<T: Sendable>(
        capability: String,
        operation: @escaping @Sendable (MarketDataProvider) async throws -> T
    ) async throws -> T {
        let sources: [MarketDataSource]
        if mode == .automatic {
            sources = [.eastmoney, .tencent, .yahoo]
        } else {
            sources = lockedSources
        }
        return try await runCandidates(sources, capability: capability, operation: operation)
    }

    private func runCandidates<T: Sendable>(
        _ sources: [MarketDataSource],
        capability: String,
        operation: @escaping @Sendable (MarketDataProvider) async throws -> T
    ) async throws -> T {
        var errors: [String] = []
        for source in sources {
            guard let provider = providers[source] else { continue }
            do {
                return try await AsyncDeadline.run(seconds: 2, provider: provider.name) {
                    try await operation(provider)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                errors.append("\(provider.name): \(error.localizedDescription)")
                if mode != .automatic { throw error }
            }
        }
        if errors.isEmpty {
            throw DataSourceError.unsupported(capability: capability, provider: name)
        }
        throw DataSourceError.allSourcesFailed(errors.joined(separator: "; "))
    }

    private func sources(for market: Market) -> [MarketDataSource] {
        guard mode == .automatic else { return lockedSources }
        switch market {
        case .us: return [.yahoo, .tencent, .eastmoney]
        case .sh, .sz, .hk: return [.tencent, .yahoo, .eastmoney]
        }
    }

    private var lockedSources: [MarketDataSource] {
        switch mode {
        case .automatic: return []
        case .eastmoney: return [.eastmoney]
        case .tencent: return [.tencent]
        case .yahoo: return [.yahoo]
        }
    }
}

enum AsyncDeadline {
    static func run<T: Sendable>(
        seconds: TimeInterval,
        provider: String,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw DataSourceError.timeout(provider: provider)
            }
            guard let result = try await group.next() else {
                throw DataSourceError.timeout(provider: provider)
            }
            group.cancelAll()
            return result
        }
    }
}
