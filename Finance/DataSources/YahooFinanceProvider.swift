import Foundation

/// Yahoo Finance 公开行情接口数据源。
///
/// yfinance（Python 库）底层调用的就是 query1.finance.yahoo.com 的
/// chart / search 公开端点，这里用 Swift 直接访问同一批端点，
/// 等价于「数据源切换为 yfinance」。
///
/// ⚠️ 能力范围说明（找不到数据源的项）：
/// - 五档盘口、逐笔明细：Yahoo 不提供 → `quoteDetail` 盘口返回 nil，`tickTrades` 抛 unsupported
/// - 排行榜、板块、涨停池、新股日历、全局要闻：yfinance 无对应接口 → 抛 unsupported
/// - F10 概况：yfinance 走 quoteSummary 端点，2023 年后需要 cookie+crumb 鉴权，
///   无法稳定公开访问 → 抛 unsupported
/// UI 收到 unsupported 错误会显示「当前数据源不支持」占位，并提示切回东方财富源。
struct YahooFinanceProvider: MarketDataProvider {
    let name = "Yahoo Finance (yfinance)"

    // MARK: - 行情快照

    /// 批量行情。Yahoo 的批量 quote 接口(v7)需要 crumb 鉴权，
    /// 故用 chart 接口的 meta 字段逐票并发获取（与 yfinance fast_info 同源）。
    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        try await withThrowingTaskGroup(of: (Int, Quote?).self) { group in
            for (index, security) in securities.enumerated() {
                group.addTask {
                    let quote = try? await self.chartQuote(for: security)
                    return (index, quote)
                }
            }
            var results = [Quote?](repeating: nil, count: securities.count)
            for try await (index, quote) in group {
                results[index] = quote
            }
            return results.compactMap { $0 }
        }
    }

    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        let quote = try await chartQuote(for: security)
        // ⚠️ Yahoo 无五档盘口数据，返回 nil，详情页盘口区显示「数据源不支持」
        return (quote, nil)
    }

    /// 用 chart 接口的 meta 拼一个快照
    private func chartQuote(for security: SecurityID) async throws -> Quote {
        let url = "https://query1.finance.yahoo.com/v8/finance/chart/\(security.yahooSymbolURLSafe)?range=1d&interval=1d&includePrePost=false"
        let json = try await HTTPClient.getJSON(url)
        return try Self.parseChartQuote(json, security: security, receivedAt: Date())
    }

    /// 脱敏 fixture 可直接覆盖的标准化边界。
    static func parseChartQuote(
        _ json: [String: Any],
        security: SecurityID,
        receivedAt: Date
    ) throws -> Quote {
        guard let result = json.dict("chart")?.dictArray("result")?.first,
              let meta = result.dict("meta") else {
            throw DataSourceError.badResponse("chart 无 meta")
        }
        guard let lastPrice = meta.double("regularMarketPrice"),
              lastPrice.isFinite, lastPrice > 0 else {
            throw DataSourceError.badResponse("chart meta 缺少有效价格")
        }
        var quote = Quote(security: security,
                          name: meta.string("shortName") ?? meta.string("longName") ?? security.code)
        quote.lastPrice = lastPrice
        quote.prevClose = meta.double("chartPreviousClose") ?? meta.double("previousClose")
        quote.high = meta.double("regularMarketDayHigh")
        quote.low = meta.double("regularMarketDayLow")
        quote.volume = meta.double("regularMarketVolume")
        quote.high52w = meta.double("fiftyTwoWeekHigh")
        quote.low52w = meta.double("fiftyTwoWeekLow")
        // 今开从当日日线取
        if let quoteData = result.dict("indicators")?.dictArray("quote")?.first,
           let opens = quoteData.array("open") {
            quote.open = (opens.first as? NSNumber)?.doubleValue
        }
        let observedAt = meta.double("regularMarketTime").map(Date.init(timeIntervalSince1970:))
        quote.observation = SourceObservation.make(
            source: .yahoo,
            observedAt: observedAt,
            receivedAt: receivedAt,
            delay: .unknown,
            market: security.market
        )
        return quote
    }

    // MARK: - 走势图

    /// 分时（chart 接口，与 yfinance history(period="1d", interval="1m") 同源）。
    /// 五日模式用 5 分钟档（Yahoo 1 分钟档跨多日数据量过大）。
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        let range = days > 1 ? "5d" : "1d"
        let interval = days > 1 ? "5m" : "1m"
        let url = "https://query1.finance.yahoo.com/v8/finance/chart/\(security.yahooSymbolURLSafe)?range=\(range)&interval=\(interval)&includePrePost=false"
        let (bars, prevClose) = try await chartSeries(url: url)
        var points: [MinutePoint] = []
        points.reserveCapacity(bars.count)
        // Yahoo 不提供均价线，用累计成交额/累计成交量估算（成交额以每分钟收盘价×量近似）
        var cumAmount = 0.0
        var cumVolume = 0.0
        for bar in bars {
            cumAmount += bar.close * bar.volume
            cumVolume += bar.volume
            points.append(MinutePoint(
                time: bar.date,
                price: bar.close,
                avgPrice: cumVolume > 0 ? cumAmount / cumVolume : nil,
                volume: bar.volume))
        }
        return MinuteChart(prevClose: prevClose ?? points.first?.price ?? 0,
                           points: points,
                           market: security.market)
    }

    /// K 线（与 yfinance history() 同源）。
    /// 前复权用响应自带的 adjclose 序列换算（yfinance auto_adjust 同理）；
    /// Yahoo 无后复权数据 → 抛 unsupported，UI 显示占位并提示切换。
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        if adjust == .hfq {
            throw DataSourceError.unsupported(capability: "后复权K线", provider: name)
        }
        let interval: String
        let range: String
        switch period {
        case .day: interval = "1d"; range = "2y"
        case .week: interval = "1wk"; range = "10y"
        case .month: interval = "1mo"; range = "max"
        case .min1: interval = "1m"; range = "1d"
        case .min5: interval = "5m"; range = "5d"
        case .min15: interval = "15m"; range = "5d"
        case .min30: interval = "30m"; range = "1mo"
        case .min60: interval = "60m"; range = "1mo"
        case .min120:
            throw DataSourceError.unsupported(capability: "120分K线", provider: name)
        }
        let url = "https://query1.finance.yahoo.com/v8/finance/chart/\(security.yahooSymbolURLSafe)?range=\(range)&interval=\(interval)&includePrePost=false"
        // 分钟线无除权问题，仅日/周/月做前复权换算
        let (bars, _) = try await chartSeries(url: url, applyQfq: adjust == .qfq && !period.isIntraday)
        return bars.count > count ? Array(bars.suffix(count)) : bars
    }

    /// 解析 chart 接口的时间序列，返回 (K线数组, 昨收)。
    /// applyQfq: 用 indicators.adjclose 按比例缩放 OHLC（缺 adjclose 时回落原始价）。
    private func chartSeries(url: String, applyQfq: Bool = false) async throws -> ([KLineBar], Double?) {
        let json = try await HTTPClient.getJSON(url)
        guard let result = json.dict("chart")?.dictArray("result")?.first else {
            throw DataSourceError.badResponse("chart 无 result")
        }
        let prevClose = result.dict("meta")?.double("chartPreviousClose")
            ?? result.dict("meta")?.double("previousClose")
        guard let timestamps = result.array("timestamp") as? [NSNumber],
              let quote = result.dict("indicators")?.dictArray("quote")?.first else {
            return ([], prevClose)
        }
        // OHLCV 数组与 timestamp 等长，缺数据的点是 NSNull
        let opens = quote.array("open") ?? []
        let highs = quote.array("high") ?? []
        let lows = quote.array("low") ?? []
        let closes = quote.array("close") ?? []
        let volumes = quote.array("volume") ?? []
        let adjCloses = applyQfq
            ? (result.dict("indicators")?.dictArray("adjclose")?.first?.array("adjclose") ?? [])
            : []
        func value(_ array: [Any], _ index: Int) -> Double? {
            guard index < array.count else { return nil }
            return (array[index] as? NSNumber)?.doubleValue
        }
        var bars: [KLineBar] = []
        bars.reserveCapacity(timestamps.count)
        for (index, ts) in timestamps.enumerated() {
            guard let open = value(opens, index), let high = value(highs, index),
                  let low = value(lows, index), let close = value(closes, index) else { continue }
            var bar = KLineBar(
                date: Date(timeIntervalSince1970: ts.doubleValue),
                open: open, high: high, low: low, close: close,
                volume: value(volumes, index) ?? 0,
                amount: nil) // ⚠️ Yahoo 不提供成交额字段
            // 前复权：按 adjclose/close 比例缩放整根 K 线
            if let adjusted = value(adjCloses, index) {
                bar = Self.applyForwardAdjust(bar: bar, adjClose: adjusted)
            }
            bars.append(bar)
        }
        return (ChartSeriesSanitizer.sanitizeBars(bars), prevClose)
    }

    /// Scales OHLC by `adjClose / close` (yfinance auto_adjust semantics). Volume is unchanged.
    static func applyForwardAdjust(bar: KLineBar, adjClose: Double) -> KLineBar {
        guard bar.close > 0, adjClose.isFinite else { return bar }
        let factor = adjClose / bar.close
        return KLineBar(
            date: bar.date,
            open: bar.open * factor,
            high: bar.high * factor,
            low: bar.low * factor,
            close: adjClose,
            volume: bar.volume,
            amount: bar.amount
        )
    }

    // MARK: - 逐笔 / 排行 / 板块 —— Yahoo 无此数据

    func tickTrades(for security: SecurityID) async throws -> [TickTrade] {
        throw DataSourceError.unsupported(capability: "逐笔成交明细", provider: name)
    }

    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        throw DataSourceError.unsupported(capability: "排行榜", provider: name)
    }

    func boards(kind: BoardKind) async throws -> [BoardItem] {
        throw DataSourceError.unsupported(capability: "板块行情", provider: name)
    }

    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
        throw DataSourceError.unsupported(capability: "板块成分股", provider: name)
    }

    // MARK: - 搜索

    /// 证券搜索（yfinance 的 Search 同源端点）
    func search(keyword: String) async throws -> [SearchResult] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? keyword
        let url = "https://query1.finance.yahoo.com/v1/finance/search?q=\(encoded)&quotesCount=20&newsCount=0"
        let json = try await HTTPClient.getJSON(url)
        guard let quotes = json.dictArray("quotes") else { return [] }
        return quotes.compactMap { d in
            guard let symbol = d.string("symbol") else { return nil }
            let name = d.string("shortname") ?? d.string("longname") ?? symbol
            let exchange = d.string("exchange") ?? ""
            let market: Market
            var code = symbol
            switch exchange {
            case "SHH": market = .sh; code = String(symbol.prefix(6))
            case "SHZ": market = .sz; code = String(symbol.prefix(6))
            case "HKG":
                market = .hk
                // Yahoo 港股符号为 4 位（0700.HK），补零到 5 位与东财/腾讯约定一致，
                // 否则该自选切回其他数据源后拿不到行情；
                // 指数符号（^HSI）剥掉 "^"——内部规范码不带 ^（iOS 15/16 下 ^ 会让 URL 变 nil）
                code = symbol.replacingOccurrences(of: ".HK", with: "")
                if code.hasPrefix("^") { code.removeFirst() }
                while code.count < 5, code.allSatisfy({ $0.isNumber }) { code = "0" + code }
            default:
                guard d.string("quoteType") == "EQUITY" || d.string("quoteType") == "INDEX" else { return nil }
                market = .us
                if code.hasPrefix("^") { code.removeFirst() } // ^DJI → DJI（各源符号由 SecurityID 映射生成）
            }
            return SearchResult(
                security: SecurityID(market: market, code: code),
                name: name,
                typeName: d.string("typeDisp") ?? exchange)
        }
    }

    // MARK: - 资讯

    /// 个股新闻走 search 端点的 news 字段（yfinance Ticker.news 同源）。
    /// ⚠️ 全局财经要闻 yfinance 无对应接口 → unsupported。
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        guard let security = security else {
            throw DataSourceError.unsupported(capability: "全局财经要闻", provider: name)
        }
        let url = "https://query1.finance.yahoo.com/v1/finance/search?q=\(security.yahooSymbolURLSafe)&quotesCount=0&newsCount=\(count)"
        let json = try await HTTPClient.getJSON(url)
        guard let items = json.dictArray("news") else { return [] }
        return items.compactMap { d in
            guard let title = d.string("title") else { return nil }
            return NewsItem(
                id: d.string("uuid") ?? title,
                title: title,
                summary: nil, // ⚠️ Yahoo news 接口不返回摘要
                source: d.string("publisher"),
                publishedAt: d.double("providerPublishTime").map { Date(timeIntervalSince1970: $0) },
                url: d.string("link").flatMap { URL(string: $0) })
        }
    }

    // MARK: - F10 / 新股 / 涨停 —— 无公开数据源

    func profile(for security: SecurityID) async throws -> StockProfile {
        // yfinance 的公司概况走 quoteSummary 端点，现需 cookie+crumb 鉴权，无法稳定公开访问
        throw DataSourceError.unsupported(capability: "F10 个股概况", provider: name)
    }

    func ipoCalendar() async throws -> [IPOItem] {
        throw DataSourceError.unsupported(capability: "新股申购日历", provider: name)
    }

    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
        throw DataSourceError.unsupported(capability: kind.rawValue, provider: name)
    }
}
