import Foundation

// MARK: - 排行榜

/// 排行类型。
enum RankingType: String, CaseIterable, Identifiable, Sendable {
    case gainers = "涨幅榜"
    case losers = "跌幅榜"
    case changeAmount = "涨跌额"
    case volume = "成交量"
    case amount = "成交额"
    case turnover = "换手率"
    case volumeRatio = "量比"
    case amplitude = "振幅"

    var id: String { rawValue }

    static let marketDiscoveryCases: [RankingType] = [
        .gainers, .losers, .changeAmount, .volume, .amount, .turnover,
    ]
}

/// 排行榜的市场范围
enum RankingScope: String, CaseIterable, Identifiable, Sendable {
    case shsz = "沪深A"
    case sh = "沪A"
    case sz = "深A"
    case hk = "港股"
    case us = "美股"

    var id: String { rawValue }
}

// MARK: - 板块

/// 板块类型。
enum BoardKind: String, CaseIterable, Identifiable, Sendable {
    case industry = "行业"
    case concept = "概念"
    case region = "地域"

    var id: String { rawValue }
}

/// 板块条目。
struct BoardItem: Identifiable, Sendable {
    let code: String           // 东财板块代码，如 BK0475
    let name: String
    var changePercent: Double?
    var totalMarketCap: Double?
    var leaderName: String?    // 领涨股
    var leaderChangePercent: Double?

    var id: String { code }
}

// MARK: - 资讯

/// 资讯/新闻条目。
struct NewsItem: Identifiable, Sendable {
    let id: String
    let title: String
    let summary: String?
    let source: String?
    let publishedAt: Date?
    let url: URL?
}

// MARK: - 搜索

/// 搜索结果条目，支持股票代码、名称和拼音联想。
struct SearchResult: Identifiable, Sendable {
    let security: SecurityID
    let name: String
    let typeName: String   // 沪A / 深A / 港股 / 指数 …

    var id: String { security.id }
}

// MARK: - F10 基本面

/// 个股概况与主要指标。
/// 字段以东财(akshare stock_individual_info_em)能提供的为准；
/// ⚠️ F10 深度数据（股东户数明细、分红送配、财务报表全表等）见 README 缺失标注。
struct StockProfile: Sendable {
    var name: String?
    var industry: String?      // 所属行业
    var listingDate: String?   // 上市时间
    var totalShares: Double?   // 总股本
    var floatShares: Double?   // 流通股
    var totalMarketCap: Double?
    var floatMarketCap: Double?
    var eps: Double?           // 每股收益
    var bvps: Double?          // 每股净资产
    var roe: Double?           // 净资产收益率 %
    var revenue: Double?       // 营业收入
    var netProfit: Double?     // 净利润
    var revenueYoY: Double?    // 营收同比 %
    var netProfitYoY: Double?  // 净利同比 %
    var source: MarketDataSource?
}

// MARK: - 新股日历

/// 新股申购条目。
/// 数据源：东财新股申购列表（akshare stock_xgsglb_em）。
struct IPOItem: Identifiable, Sendable {
    let code: String          // 申购代码
    let name: String
    var market: String?       // 上市地
    var issuePrice: Double?   // 发行价
    var peRatio: Double?      // 发行市盈率
    var applyDate: String?    // 申购日期
    var listingDate: String?  // 上市日期
    var lotRate: Double?      // 中签率 %
    var firstDayGain: Double? // 首日涨幅 %（已上市）
    var observation: SourceObservation?

    var id: String { code }
}

// MARK: - 涨跌统计

/// 市场涨跌统计。
struct MarketBreadth: Sendable {
    var riseCount = 0            // 上涨家数
    var fallCount = 0            // 下跌家数
    var flatCount = 0            // 平盘家数
    var limitUpCount = 0         // 涨停（≥9.9% 简化判定，含 20cm 板按 19.9%）
    var limitDownCount = 0       // 跌停
    /// 涨跌分布直方图（9 档）：
    /// 跌停 / <-5% / -5~-2% / -2~0% / 平 / 0~2% / 2~5% / >5% / 涨停
    var buckets: [Int] = Array(repeating: 0, count: 9)
    var methodologyNote: String?
    var observation: SourceObservation?

    static let bucketLabels = ["跌停", "<-5%", "-5~-2", "-2~0", "平", "0~2", "2~5", ">5%", "涨停"]
}

// MARK: - 股池（涨停/炸板/跌停/强势）

/// 股池类型，覆盖公开的涨停专题股池。
enum StockPoolKind: String, CaseIterable, Identifiable, Sendable {
    case limitUp = "涨停池"
    case broken = "炸板池"
    case limitDown = "跌停池"
    case strong = "强势股"

    var id: String { rawValue }
}

// MARK: - 资金流向

/// 个股当日资金流（主力/超大/大/中/小单净流入）。
/// 个股资金流的基础字段。
/// （DDX/BBD 等自研指标无公开数据源，见 README）。
struct FundFlowToday: Sendable {
    var mainNet: Double?
    var ultraLargeNet: Double?
    var largeNet: Double?
    var mediumNet: Double?
    var smallNet: Double?
    var mainTrend: [(time: String, value: Double)] = []
    var unit: String = "元"
    var source: MarketDataSource?
    var observedAt: Date?
    var receivedAt: Date?
}

/// 资金流排行条目
struct FundFlowRankItem: Identifiable, Sendable {
    let security: SecurityID
    let name: String
    var lastPrice: Double?
    var changePercent: Double?
    var mainNet: Double?       // 主力净流入额
    var mainNetRatio: Double?  // 主力净占比 %

    var id: String { security.id }
}

// MARK: - 龙虎榜

/// 龙虎榜列表级数据。
/// 数据源：东财数据中心（akshare stock_lhb_detail_em）。
struct DragonTigerItem: Identifiable, Sendable {
    let id = UUID()
    let security: SecurityID
    let name: String
    var tradeDate: String?
    var reason: String?
    var closePrice: Double?
    var changePercent: Double?
    var netBuyAmount: Double?
    var buyAmount: Double?
    var sellAmount: Double?
    var turnoverRate: Double?
    var includesBrokerDetails: Bool = false
}

// MARK: - Ticket 08 report period

enum FinancialPeriodKind: String, Equatable, Sendable {
    case annual, quarterly, other
    var displayName: String {
        switch self {
        case .annual: return "年报"
        case .quarterly: return "季报"
        case .other: return "其他"
        }
    }
}

// MARK: - F10 深度数据

/// 十大流通股东条目（akshare stock_gdfx_free_top_10_em 同源）
struct HolderItem: Identifiable, Sendable {
    let id = UUID()
    let rank: Int
    let name: String
    var shares: Double?        // 持股数
    var ratio: Double?         // 占流通股比 %
    var change: String?        // 增减（新进/增持数/不变）
    var endDate: String?       // 报告期
}

/// 分红送配条目（akshare 分红送配详情同源）
struct DividendItem: Identifiable, Sendable {
    let id = UUID()
    var plan: String?
    var exDate: String?
    var recordDate: String?
    var reportDate: String?
    var status: String?
    var basis: String?
}

/// 主要财务指标（单报告期）
struct FinancialPeriodItem: Identifiable, Sendable {
    let id = UUID()
    var reportDate: String?
    var periodKind: FinancialPeriodKind = .other
    var eps: Double?
    var bvps: Double?
    var roe: Double?
    var revenue: Double?
    var revenueYoY: Double?
    var netProfit: Double?
    var netProfitYoY: Double?
    var grossMargin: Double?
    var debtRatio: Double?
}

// MARK: - 可转债

/// 可转债条目。
/// 数据源：东财数据中心可转债列表。
struct ConvertibleBond: Identifiable, Sendable {
    let security: SecurityID
    let name: String
    var stockCode: String?
    var stockName: String?
    var convertPrice: Double?
    var listingDate: String?
    var lastPrice: Double?
    var changePercent: Double?
    var stockPrice: Double?
    var convertValue: Double?
    var premiumRate: Double?
    var id: String { security.id }
}

// MARK: - AH 比价

/// AH 股比价条目。
struct AHPair: Identifiable, Sendable {
    let id = UUID()
    let name: String
    var aSecurity: SecurityID?
    var hSecurity: SecurityID?
    var aPrice: Double?
    var hPrice: Double?
    var aChangePercent: Double?
    var hChangePercent: Double?
    var premiumRate: Double?
    var aCurrency: String = "CNY"
    var hCurrency: String = "HKD"
    var premiumSource: String?
}

// MARK: - 资讯频道

/// 资讯频道。
/// 东财 getNewsByColumns 的多个 column 频道 + 7×24 快讯（getFastNewsList）。
enum NewsChannel: String, CaseIterable, Identifiable, Sendable {
    case flash = "7×24"
    case headline = "要闻"
    case company = "公司"
    case global = "环球"
    case strategy = "策略"

    var id: String { rawValue }

    /// 东财 getNewsByColumns 的 column 值（flash 走 getFastNewsList 专用接口）
    var emColumn: String? {
        switch self {
        case .flash: return nil
        case .headline: return "350"
        case .company: return "354"
        case .global: return "356"
        case .strategy: return "405"
        }
    }
}

// MARK: - 沪深港通

/// 沪深港通资金概览。
/// ⚠️ 2024-08 后北向（沪股通/深股通）净买入停止披露，仅剩当日成交额；
/// 南向（港股通）仍披露买卖与净买入。
struct HSGTSummary: Sendable {
    var date: String?
    var northTradeAmount: Double?
    var northNetBuy: Double? = nil
    var southNetBuy: Double?
    var southBuy: Double?
    var southSell: Double?
    var southAccumulated: Double?
    var northboundNetBuyDiscontinued: Bool = true
    var observation: SourceObservation?
}

// MARK: - 涨停雷达

/// 涨停股池条目。
/// 数据源：东财涨停池（akshare stock_zt_pool_em）。
struct LimitUpItem: Identifiable, Sendable {
    let security: SecurityID
    let name: String
    var lastPrice: Double?
    var changePercent: Double?
    var sealAmount: Double?     // 封板/封单资金
    var firstSealTime: String?  // 首次(涨停池)/最后(跌停池)封板时间
    var breakCount: Int?        // 炸板/开板次数
    var streak: Int?            // 连板数(涨停池 lbc)/连续跌停天数(跌停池 days)
    var industry: String?
    var reason: String?
    var observation: SourceObservation?

    var id: String { security.id }
}


// MARK: - Ticket 08 fund-flow ranking sort

enum FundFlowRankSort: String, CaseIterable, Identifiable, Sendable {
    case mainNetDesc = "主力净流入"
    case mainRatioDesc = "主力净占比"
    case changePercentDesc = "涨跌幅"
    var id: String { rawValue }
    func sorted(_ items: [FundFlowRankItem]) -> [FundFlowRankItem] {
        switch self {
        case .mainNetDesc:
            return items.sorted { ($0.mainNet ?? -.infinity) > ($1.mainNet ?? -.infinity) }
        case .mainRatioDesc:
            return items.sorted { ($0.mainNetRatio ?? -.infinity) > ($1.mainNetRatio ?? -.infinity) }
        case .changePercentDesc:
            return items.sorted { ($0.changePercent ?? -.infinity) > ($1.changePercent ?? -.infinity) }
        }
    }
}
