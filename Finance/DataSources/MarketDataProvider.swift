import Foundation

enum MarketDataCapability {
    case snapshot
    case search
    case chart
    case orderBook
    case extendedContent
}

/// Ticket 02 的最小应用级路由策略。健康度、熔断和跨源回退由 Ticket 04 扩展；
/// 这里先确保 A 股快照经明确策略进入腾讯适配器，而不是由页面选择 Provider。
enum MarketDataRouting {
    static func source(
        for market: Market,
        capability: MarketDataCapability,
        mode: DataSourceKind
    ) -> MarketDataSource {
        switch mode {
        case .eastmoney: return .eastmoney
        case .tencent: return .tencent
        case .yahoo: return .yahoo
        case .automatic:
            switch capability {
            case .snapshot, .search, .chart, .orderBook:
                return market == .us ? .yahoo : .tencent
            case .extendedContent:
                return .eastmoney
            }
        }
    }
}

// MARK: - 数据源错误

enum DataSourceError: LocalizedError {
    /// 当前数据源不支持该能力（例如 Yahoo 无五档盘口）。
    /// UI 收到此错误时应展示「当前数据源不支持」占位视图。
    case unsupported(capability: String, provider: String)
    case badResponse(String)
    case network(Error)
    case timeout(provider: String)
    case allSourcesFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let capability, let provider):
            return "\(provider) 数据源不提供「\(capability)」数据"
        case .badResponse(let message):
            return "数据解析失败: \(message)"
        case .network(let error):
            return "网络错误: \(error.localizedDescription)"
        case .timeout(let provider):
            return "\(provider) 请求超时，已尝试备用源"
        case .allSourcesFailed(let message):
            return "所有可用数据源均失败: \(message)"
        }
    }
}


// MARK: - 数据源协议

/// 行情数据源抽象。
///
/// 两个实现：
/// - `EastmoneyProvider`：东方财富公开接口，即 akshare 大部分股票接口的底层数据源
/// - `YahooFinanceProvider`：Yahoo Finance 公开接口，即 yfinance 的底层数据源
///
/// ⚠️ 交易、账户、Level-2、资金流向推送等服务没有公开数据源可替代，
/// 不在本协议范围内，详见项目 README「数据源缺失清单」。
protocol MarketDataProvider: Sendable {
    var name: String { get }
    var cacheIdentity: String { get }

    /// 批量行情快照（自选列表、指数横条使用）
    func quotes(for securities: [SecurityID]) async throws -> [Quote]

    /// 个股详细快照（详情页顶部使用，字段比列表更全）
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?)

    /// 分时走势。days=1 为当日，days=5 为五日。
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart

    /// K 线（adjust 仅对日/周/月有效）
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar]

    /// 逐笔成交明细
    func tickTrades(for security: SecurityID) async throws -> [TickTrade]

    /// 排行榜
    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote]

    /// 板块列表
    func boards(kind: BoardKind) async throws -> [BoardItem]

    /// 板块成分股
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote]

    /// 搜索（代码/名称/拼音）
    func search(keyword: String) async throws -> [SearchResult]

    /// 资讯列表。security 为 nil 时返回全局财经要闻，否则返回个股新闻
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem]

    /// F10 个股概况
    func profile(for security: SecurityID) async throws -> StockProfile

    /// 新股申购日历
    func ipoCalendar() async throws -> [IPOItem]

    /// 股池（涨停/炸板/跌停/强势）
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem]

    // MARK: 扩展能力（并非所有数据源都提供，默认实现抛 unsupported）

    /// 市场涨跌统计（涨跌家数 + 涨跌分布）
    func marketBreadth() async throws -> MarketBreadth

    /// 个股当日资金流
    func fundFlow(for security: SecurityID) async throws -> FundFlowToday

    /// 主力资金流排行
    func fundFlowRanking(count: Int) async throws -> [FundFlowRankItem]

    /// 龙虎榜（最近若干交易日）
    func dragonTiger(count: Int) async throws -> [DragonTigerItem]

    /// 十大流通股东（最新报告期）
    func topHolders(for security: SecurityID) async throws -> [HolderItem]

    /// 分红送配历史
    func dividends(for security: SecurityID) async throws -> [DividendItem]

    /// 主要财务指标（历史多期）
    func financialHistory(for security: SecurityID) async throws -> [FinancialPeriodItem]

    /// 可转债列表
    func convertibleBonds(count: Int) async throws -> [ConvertibleBond]

    /// AH 股比价
    func ahComparison(count: Int) async throws -> [AHPair]

    /// 资讯频道流（要闻 / 7×24 快讯 / 公司 / 环球 / 策略）
    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem]

    /// 沪深港通资金概览
    func hsgtSummary() async throws -> HSGTSummary
}

// MARK: - 扩展能力的默认实现（数据源未覆盖时明确报「不支持」，UI 显示占位）

extension MarketDataProvider {
    var cacheIdentity: String { String(reflecting: type(of: self)) }

    func marketBreadth() async throws -> MarketBreadth {
        throw DataSourceError.unsupported(capability: "涨跌统计", provider: name)
    }
    func fundFlow(for security: SecurityID) async throws -> FundFlowToday {
        throw DataSourceError.unsupported(capability: "个股资金流", provider: name)
    }
    func fundFlowRanking(count: Int) async throws -> [FundFlowRankItem] {
        throw DataSourceError.unsupported(capability: "资金流排行", provider: name)
    }
    func dragonTiger(count: Int) async throws -> [DragonTigerItem] {
        throw DataSourceError.unsupported(capability: "龙虎榜", provider: name)
    }
    func topHolders(for security: SecurityID) async throws -> [HolderItem] {
        throw DataSourceError.unsupported(capability: "十大流通股东", provider: name)
    }
    func dividends(for security: SecurityID) async throws -> [DividendItem] {
        throw DataSourceError.unsupported(capability: "分红送配", provider: name)
    }
    func financialHistory(for security: SecurityID) async throws -> [FinancialPeriodItem] {
        throw DataSourceError.unsupported(capability: "财务指标", provider: name)
    }
    func convertibleBonds(count: Int) async throws -> [ConvertibleBond] {
        throw DataSourceError.unsupported(capability: "可转债列表", provider: name)
    }
    func ahComparison(count: Int) async throws -> [AHPair] {
        throw DataSourceError.unsupported(capability: "AH 股比价", provider: name)
    }
    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem] {
        // 默认用全局要闻兜底
        try await news(for: nil, count: count)
    }
    func hsgtSummary() async throws -> HSGTSummary {
        throw DataSourceError.unsupported(capability: "沪深港通资金", provider: name)
    }
}


// MARK: - HTTP 工具

enum HTTPClient {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    /// GET 请求并返回 Data。所有数据源都是公开 HTTP 接口，带上浏览器 UA 防止被拒。
    /// timeout 默认 8s（原 15s 太长，接口不可达时会拖慢回退源的切换）。
    static func get(_ urlString: String, timeout: TimeInterval = 8) async throws -> Data {
        // iOS 15/16 的严格 URL 解析器对 "^" 等字符返回 nil（iOS 17+ 才自动转义）。
        // 符号层已规范化不带 ^，此处兜底转义历史遗留数据，防止一个坏符号毒化整批请求。
        guard let url = URL(string: urlString)
            ?? URL(string: urlString.replacingOccurrences(of: "^", with: "%5E")) else {
            throw DataSourceError.badResponse("非法 URL")
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" else {
            throw DataSourceError.badResponse("仅允许 HTTPS 传输")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 15_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.2 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DataSourceError.badResponse("HTTP \(http.statusCode)")
            }
            return data
        } catch let error as DataSourceError {
            throw error
        } catch {
            throw DataSourceError.network(error)
        }
    }

    static func getJSON(_ urlString: String, timeout: TimeInterval = 8) async throws -> [String: Any] {
        let data = try await get(urlString, timeout: timeout)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DataSourceError.badResponse("响应不是 JSON 对象")
        }
        return obj
    }
}

// MARK: - JSON 取值便利方法

extension Dictionary where Key == String, Value == Any {
    func dict(_ key: String) -> [String: Any]? { self[key] as? [String: Any] }
    func array(_ key: String) -> [Any]? { self[key] as? [Any] }
    func dictArray(_ key: String) -> [[String: Any]]? { self[key] as? [[String: Any]] }
    func string(_ key: String) -> String? { self[key] as? String }

    /// 东财接口的数值字段可能是 Number、字符串或占位符 "-"
    func double(_ key: String) -> Double? {
        if let n = self[key] as? NSNumber { return n.doubleValue }
        if let s = self[key] as? String { return Double(s) }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let n = self[key] as? NSNumber { return n.intValue }
        if let s = self[key] as? String { return Int(s) }
        return nil
    }
}
