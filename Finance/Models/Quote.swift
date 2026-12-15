import Foundation

// MARK: - 市场

struct TradingSession: Equatable, Sendable {
    let openMinute: Int
    let closeMinute: Int

    init(openHour: Int, openMinute: Int, closeHour: Int, closeMinute: Int) {
        self.openMinute = openHour * 60 + openMinute
        self.closeMinute = closeHour * 60 + closeMinute
    }

    var range: ClosedRange<Int> { openMinute...closeMinute }
    var open: String { Self.label(for: openMinute) }
    var close: String { Self.label(for: closeMinute) }

    private static func label(for minuteOfDay: Int) -> String {
        String(format: "%02d:%02d", minuteOfDay / 60, minuteOfDay % 60)
    }
}

/// 支持的市场，各自具有小数位、成交量单位和交易时段。
enum Market: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case sh   // 上海
    case sz   // 深圳
    case hk   // 香港
    case us   // 美国（Yahoo 数据源额外支持）

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sh: return "沪"
        case .sz: return "深"
        case .hk: return "港"
        case .us: return "美"
        }
    }

    /// 价格默认小数位。
    var priceDecimals: Int {
        switch self {
        case .sh, .sz: return 2
        case .hk: return 3
        case .us: return 2
        }
    }

    /// 交易时段（本地交易所时间, 对应 market.json 的 timezone 字段）
    var tradingSessions: [TradingSession] {
        switch self {
        case .sh, .sz:
            return [
                TradingSession(openHour: 9, openMinute: 30, closeHour: 11, closeMinute: 30),
                TradingSession(openHour: 13, openMinute: 0, closeHour: 15, closeMinute: 0),
            ]
        case .hk:
            return [
                TradingSession(openHour: 9, openMinute: 30, closeHour: 12, closeMinute: 0),
                TradingSession(openHour: 13, openMinute: 0, closeHour: 16, closeMinute: 0),
            ]
        case .us:
            return [TradingSession(openHour: 9, openMinute: 30, closeHour: 16, closeMinute: 0)]
        }
    }

    /// 每个交易日的分时采样点数（用于分时图横轴）
    var minutesPerDay: Int {
        switch self {
        case .sh, .sz: return 242
        case .hk: return 332
        case .us: return 391
        }
    }

    var exchangeTimeZone: TimeZone {
        switch self {
        case .sh, .sz: return TimeZone(identifier: "Asia/Shanghai")!
        case .hk: return TimeZone(identifier: "Asia/Hong_Kong")!
        case .us: return TimeZone(identifier: "America/New_York")!
        }
    }

    var currencyCode: String {
        switch self {
        case .sh, .sz: return "CNY"
        case .hk: return "HKD"
        case .us: return "USD"
        }
    }
}

// MARK: - 证券标识

/// 证券唯一标识。统一使用「市场 + 代码」，
/// 各数据源内部再转换为自己的符号格式：
/// - 东方财富(akshare 底层): secid，如 1.600000 / 0.000001 / 116.00700
/// - Yahoo(yfinance 底层): 600000.SS / 000001.SZ / 0700.HK / AAPL
struct SecurityID: Hashable, Codable, Identifiable, Sendable {
    let market: Market
    let code: String

    init(market: Market, code: String) {
        self.market = market
        self.code = Self.canonicalCode(code, market: market)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let market = try container.decode(Market.self, forKey: .market)
        self.init(market: market, code: try container.decode(String.self, forKey: .code))
    }

    static func parse(_ rawSymbol: String, marketHint: Market? = nil) -> SecurityID? {
        let decoded = rawSymbol.removingPercentEncoding ?? rawSymbol
        let symbol = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !symbol.isEmpty else { return nil }
        if let marketHint { return SecurityID(market: marketHint, code: symbol) }
        let upper = symbol.uppercased()
        if upper.hasSuffix(".SS") || upper.hasSuffix(".SH") || upper.hasPrefix("SH") {
            return SecurityID(market: .sh, code: symbol)
        }
        if upper.hasSuffix(".SZ") || upper.hasPrefix("SZ") {
            return SecurityID(market: .sz, code: symbol)
        }
        if upper.hasSuffix(".HK") || upper.hasPrefix("HK") {
            return SecurityID(market: .hk, code: symbol)
        }
        if upper.hasPrefix("^") || upper.hasPrefix("US") || upper.contains(where: { $0.isLetter }) {
            return SecurityID(market: .us, code: symbol)
        }
        guard upper.count == 6, upper.allSatisfy(\.isNumber) else { return nil }
        if upper.hasPrefix("6") || upper.hasPrefix("9") { return SecurityID(market: .sh, code: upper) }
        if upper.hasPrefix("0") || upper.hasPrefix("3") { return SecurityID(market: .sz, code: upper) }
        return nil
    }

    private static func canonicalCode(_ rawCode: String, market: Market) -> String {
        var value = (rawCode.removingPercentEncoding ?? rawCode)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if value.hasPrefix("^") { value.removeFirst() }
        switch market {
        case .sh:
            value = strip(value, prefixes: ["SH.", "SH"], suffixes: [".SS", ".SH"])
            while value.count < 6, value.allSatisfy(\.isNumber) { value = "0" + value }
        case .sz:
            value = strip(value, prefixes: ["SZ.", "SZ"], suffixes: [".SZ"])
            while value.count < 6, value.allSatisfy(\.isNumber) { value = "0" + value }
        case .hk:
            value = strip(value, prefixes: ["HK.", "HK"], suffixes: [".HK"])
            while value.count < 5, value.allSatisfy(\.isNumber) { value = "0" + value }
        case .us:
            value = strip(value, prefixes: ["US.", "US"], suffixes: [".NASDAQ", ".NYSE", ".AMEX", ".OQ", ".N"])
            let aliases = ["DJIA": "DJI", "SPX": "GSPC", "INX": "GSPC"]
            value = aliases[value] ?? value
        }
        return value
    }

    private static func strip(_ value: String, prefixes: [String], suffixes: [String]) -> String {
        var result = value
        if let prefix = prefixes.first(where: { result.hasPrefix($0) }) {
            result.removeFirst(prefix.count)
        }
        if let suffix = suffixes.first(where: { result.hasSuffix($0) }) {
            result.removeLast(suffix.count)
        }
        return result
    }

    var id: String { "\(market.rawValue).\(code)" }

    /// 去掉 Yahoo 风格 "^" 前缀的裸代码。
    /// "^" 在 iOS 15/16 的严格 URL 解析器下会让整条 URL 变 nil，
    /// 内部规范代码一律不带 "^"（此属性兼容历史已保存的带 ^ 自选条目）。
    var normalizedCode: String {
        code.hasPrefix("^") ? String(code.dropFirst()) : code
    }

    /// 美股主要指数的跨源符号映射（键为内部规范码及其同义词，均大写）：
    /// 东财在市场 100 下用自己的代码，腾讯用 usXXX，Yahoo 用 ^XXX（实测验证）。
    static let usIndexSymbols: [String: (em: String, tencent: String, yahoo: String)] = [
        "DJI":  ("DJIA", "usDJI", "^DJI"),    // 道琼斯
        "DJIA": ("DJIA", "usDJI", "^DJI"),
        "IXIC": ("NDX", "usIXIC", "^IXIC"),   // 纳斯达克综合（东财代码恰为 NDX）
        "GSPC": ("SPX", "usINX", "^GSPC"),    // 标普500
        "SPX":  ("SPX", "usINX", "^GSPC"),
        "INX":  ("SPX", "usINX", "^GSPC"),
        "NDX":  ("NDX100", "usNDX", "^NDX"),  // 纳斯达克100（东财代码未证实，以腾讯/Yahoo 为准）
    ]

    /// 港股指数的 Yahoo 符号（恒生科技 Yahoo 无对应符号，缺省用 ^码 尝试）
    static let hkIndexYahooSymbols: [String: String] = [
        "HSI": "^HSI",
        "HSCEI": "^HSCE",
        "HSTECH": "^HSTECH",
    ]

    /// 东财指数代码（QuoteID 100.xxx / 124.xxx 的 Code 部分）→ 内部规范标识。
    /// 供东财搜索结果与 clist/ulist 行情解析（f13=100/124）归一使用。
    static let emIndexCodeMap: [String: (market: Market, code: String)] = [
        "DJIA": (.us, "DJI"),
        "NDX": (.us, "IXIC"),
        "SPX": (.us, "GSPC"),
        "NDX100": (.us, "NDX"),
        "HSI": (.hk, "HSI"),
        "HSCEI": (.hk, "HSCEI"),
        "HSTECH": (.hk, "HSTECH"),
    ]

    /// 东方财富 secid（akshare 系列接口使用的证券标识）。
    /// 指数：港股指数在市场 100/124（如 100.HSI、124.HSTECH，由调用方探测），
    /// 美股指数在市场 100 且用东财自己的代码（100.DJIA/100.NDX/100.SPX）。
    var emSecID: String {
        switch market {
        case .sh: return "1.\(code)"
        case .sz: return "0.\(code)"
        case .hk: return isIndex ? "100.\(normalizedCode)" : "116.\(code)"
        case .us:
            if let mapped = Self.usIndexSymbols[normalizedCode.uppercased()] {
                return "100.\(mapped.em)"
            }
            return "105.\(normalizedCode)" // 纳斯达克；纽交所 106/美交所 107 由调用方探测
        }
    }

    /// Yahoo Finance 符号（yfinance 使用的符号格式）。
    /// ⚠️ 指数符号带 "^"，参与 URL 拼接时必须用 yahooSymbolURLSafe。
    var yahooSymbol: String {
        switch market {
        case .sh: return "\(normalizedCode).SS"
        case .sz: return "\(normalizedCode).SZ"
        case .hk:
            if isIndex {
                return Self.hkIndexYahooSymbols[normalizedCode.uppercased()] ?? "^\(normalizedCode)"
            }
            // Yahoo 港股符号为 4 位数字 + .HK（如 0700.HK）
            let trimmed = code.count > 4 ? String(code.suffix(4)) : code
            return "\(trimmed).HK"
        case .us:
            if let mapped = Self.usIndexSymbols[normalizedCode.uppercased()] {
                return mapped.yahoo
            }
            return normalizedCode
        }
    }

    /// 可直接拼进 URL 的 Yahoo 符号（"^" 在 iOS 15/16 会让 URL(string:) 返回 nil）
    var yahooSymbolURLSafe: String {
        yahooSymbol.replacingOccurrences(of: "^", with: "%5E")
    }

    /// 腾讯符号（sh600000 / hk00700 / usAAPL / 指数 usDJI、hkHSI）
    var tencentSymbol: String {
        if market == .us, let mapped = Self.usIndexSymbols[normalizedCode.uppercased()] {
            return mapped.tencent
        }
        return "\(market.rawValue)\(normalizedCode)"
    }

    /// 是否为指数（简单判断：上证 000xxx/999xxx、深证 399xxx、恒指等）
    var isIndex: Bool {
        switch market {
        case .sh: return code.hasPrefix("000") || code.hasPrefix("999")
        case .sz: return code.hasPrefix("399")
        case .hk: return !normalizedCode.allSatisfy { $0.isNumber }
        case .us: return code.hasPrefix("^") || Self.usIndexSymbols[normalizedCode.uppercased()] != nil
        }
    }
}

// MARK: - 行情快照

/// 标准化后的公开行情来源。页面只读取该值，不依赖 Provider 的响应字段。
enum MarketDataSource: String, Codable, Equatable, Hashable, Sendable {
    case eastmoney
    case tencent
    case yahoo
    case sina
    case unknown

    var displayName: String {
        switch self {
        case .eastmoney: return "东方财富"
        case .tencent: return "腾讯财经"
        case .yahoo: return "Yahoo Finance"
        case .sina: return "新浪财经"
        case .unknown: return "未知来源"
        }
    }
}

/// 数据源声明的延迟口径。`bestEffort` 表示尽力实时，但不声称交易所授权实时。
enum QuoteDelay: Equatable, Sendable {
    case bestEffort
    case delayed(minutes: Int?)
    case unknown
}

enum ObservationFreshness: String, Equatable, Sendable {
    case fresh
    case stale
    case closed
    case unknown
}

enum MarketSessionStatus: String, Equatable, Sendable {
    case preMarket
    case open
    case breakTime
    case closed
    case unknown
}

enum ObservationConnectivity: String, Equatable, Sendable {
    case online
    case staleCache
    case offlineCache
}

/// 一次完整快照的来源与时间元数据。Quote 的核心字段共享同一份 observation，
/// 因而不会出现价格、昨收和涨跌幅逐字段混源。
struct SourceObservation: Equatable, Sendable {
    let source: MarketDataSource
    let market: Market
    let observedAt: Date?
    let receivedAt: Date
    let delay: QuoteDelay
    let freshness: ObservationFreshness
    let marketStatus: MarketSessionStatus
    let connectivity: ObservationConnectivity

    static func make(
        source: MarketDataSource,
        observedAt: Date?,
        receivedAt: Date,
        delay: QuoteDelay,
        market: Market,
        connectivity: ObservationConnectivity = .online
    ) -> SourceObservation {
        let status = MarketClock.status(for: market, at: observedAt ?? receivedAt)
        let freshness: ObservationFreshness
        if status != .open {
            freshness = status == .unknown ? .unknown : .closed
        } else if let observedAt {
            freshness = receivedAt.timeIntervalSince(observedAt) <= 30 ? .fresh : .stale
        } else {
            freshness = .unknown
        }
        return SourceObservation(
            source: source,
            market: market,
            observedAt: observedAt,
            receivedAt: receivedAt,
            delay: delay,
            freshness: freshness,
            marketStatus: status,
            connectivity: connectivity
        )
    }

    func markedAsCache(offline: Bool) -> SourceObservation {
        SourceObservation(
            source: source,
            market: market,
            observedAt: observedAt,
            receivedAt: receivedAt,
            delay: delay,
            freshness: freshness == .fresh ? .stale : freshness,
            marketStatus: marketStatus,
            connectivity: offline ? .offlineCache : .staleCache
        )
    }
}

enum MarketClock {
    static func status(for market: Market, at date: Date) -> MarketSessionStatus {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = market.exchangeTimeZone
        let weekday = calendar.component(.weekday, from: date)
        guard weekday != 1, weekday != 7 else { return .closed }

        let components = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else { return .unknown }
        let clockMinutes = hour * 60 + minute
        let sessions = market.tradingSessions.map(\.range)
        guard let first = sessions.first, let last = sessions.last else { return .unknown }
        if sessions.contains(where: { $0.contains(clockMinutes) }) { return .open }
        if clockMinutes < first.lowerBound { return .preMarket }
        if clockMinutes > last.upperBound { return .closed }
        return .breakTime
    }

}

/// 行情快照。
struct Quote: Identifiable, Sendable {
    let security: SecurityID
    var name: String

    var lastPrice: Double?      // 最新价
    var prevClose: Double?      // 昨收
    var open: Double?           // 今开
    var high: Double?           // 最高
    var low: Double?            // 最低
    var volume: Double?         // 成交量（股）
    var amount: Double?         // 成交额（元）
    var turnoverRate: Double?   // 换手率 %
    var peRatio: Double?        // 市盈率(动)
    var pbRatio: Double?        // 市净率
    var totalMarketCap: Double? // 总市值
    var floatMarketCap: Double? // 流通市值
    var amplitude: Double?      // 振幅 %
    var volumeRatio: Double?    // 量比
    var high52w: Double?        // 52 周最高（Yahoo 提供）
    var low52w: Double?         // 52 周最低
    var observation: SourceObservation?

    var id: String { security.id }

    /// 兼容现有界面的行情时间；新界面应读取完整 observation 元数据。
    var timestamp: Date? { observation?.observedAt ?? observation?.receivedAt }
    var currencyCode: String { security.market.currencyCode }

    func markedAsCache(offline: Bool) -> Quote {
        var copy = self
        copy.observation = observation?.markedAsCache(offline: offline)
        return copy
    }

    /// 涨跌额
    var change: Double? {
        guard let last = lastPrice, let prev = prevClose, prev != 0 else { return nil }
        return last - prev
    }

    /// 涨跌幅 %
    var changePercent: Double? {
        guard let chg = change, let prev = prevClose, prev != 0 else { return nil }
        return chg / prev * 100
    }
}

// MARK: - 五档盘口

/// 买卖五档盘口数据。
/// ⚠️ A 股由腾讯/新浪/东财公开字段提供；港美免费五档无源。
struct OrderBook: Sendable {
    struct Level: Equatable, Sendable {
        let price: Double
        let volume: Double // 股
    }
    var bids: [Level] = []
    var asks: [Level] = []
    var observation: SourceObservation?
    var isEmpty: Bool { bids.isEmpty && asks.isEmpty }
}

// MARK: - K 线

enum KLinePeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "日K"
    case week = "周K"
    case month = "月K"
    case min1 = "1分"
    case min5 = "5分"
    case min15 = "15分"
    case min30 = "30分"
    case min60 = "60分"
    case min120 = "120分"

    var id: String { rawValue }

    /// 分钟级周期（不支持复权）
    var isIntraday: Bool {
        switch self {
        case .day, .week, .month: return false
        default: return true
        }
    }
}

/// 复权方式（仅日/周/月 K 有效）。
enum KLineAdjust: String, CaseIterable, Identifiable, Sendable {
    case qfq = "前复权"
    case none = "不复权"
    case hfq = "后复权"

    var id: String { rawValue }
}

/// 单根 K 线。
struct KLineBar: Identifiable, Sendable {
    let date: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let volume: Double
    let amount: Double?

    var id: Date { date }
    var isUp: Bool { close >= open }
}

// MARK: - 分时

/// 分时图单点。
struct MinutePoint: Identifiable, Sendable {
    let time: Date
    let price: Double
    let avgPrice: Double?  // 均价线（东财提供；Yahoo 不提供，由客户端按成交额累计估算）
    let volume: Double

    var id: Date { time }
}

/// 分时数据（含昨收，用于计算涨跌和着色）
struct MinuteChart: Sendable {
    var prevClose: Double
    var points: [MinutePoint]
    var market: Market

    func freshness(at now: Date = Date()) -> ObservationFreshness {
        let status = MarketClock.status(for: market, at: now)
        guard status == .open else { return status == .unknown ? .unknown : .closed }
        guard let latest = points.last?.time else { return .unknown }
        return now.timeIntervalSince(latest) <= 120 ? .fresh : .stale
    }
}

// MARK: - 逐笔明细

/// 成交明细。
/// ⚠️ 仅东方财富公开 details 覆盖 A 股；港美无可靠免费逐笔。
struct TickTrade: Identifiable, Equatable, Sendable {
    enum Direction: Equatable, Sendable { case buy, sell, neutral }
    let id: UUID
    let time: String
    let price: Double
    let volume: Double // 手
    let direction: Direction
    init(id: UUID = UUID(), time: String, price: Double, volume: Double, direction: Direction) {
        self.id = id; self.time = time; self.price = price; self.volume = volume; self.direction = direction
    }
}
