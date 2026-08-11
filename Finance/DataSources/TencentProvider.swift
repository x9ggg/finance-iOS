import Foundation

/// 腾讯快照协议的一行字段。索引和单位只在此边界命名，领域模型不感知线协议位置。
struct TencentSnapshotFields {
    enum OrderBookSide {
        case bid
        case ask
    }

    enum Field: Int {
        case name = 1
        case lastPrice = 3
        case previousClose = 4
        case open = 5
        case volume = 6
        case observedAt = 30
        case high = 33
        case low = 34
        case amount = 37
        case turnoverRate = 38
        case peTTM = 39
        case amplitude = 43
        case floatMarketCap = 44
        case totalMarketCap = 45
        case pbRatio = 46
        case high52Week = 48
        case low52Week = 49
        case dynamicPE = 52
    }

    let values: [String]

    /// 新股、停牌股和部分指数常在 34 位后的估值字段留空或直接省略；
    /// 核心快照只要求到最低价，扩展字段逐项按可选值解析。
    var hasCoreSnapshot: Bool { values.count > Field.low.rawValue }

    func text(_ field: Field) -> String? {
        guard field.rawValue < values.count else { return nil }
        let value = values[field.rawValue]
        return value.isEmpty ? nil : value
    }

    func number(_ field: Field) -> Double? {
        text(field).flatMap(Double.init)
    }

    func orderBookLevel(side: OrderBookSide, level: Int) -> OrderBook.Level? {
        guard (0..<5).contains(level) else { return nil }
        let firstPriceIndex = side == .bid ? 9 : 19
        let priceIndex = firstPriceIndex + level * 2
        let volumeIndex = priceIndex + 1
        guard values.indices.contains(volumeIndex),
              let price = Double(values[priceIndex]),
              let volumeInLots = Double(values[volumeIndex]),
              price > 0,
              volumeInLots > 0 else { return nil }
        return OrderBook.Level(price: price, volume: volumeInLots * 100)
    }
}

/// 腾讯 `~` 分隔快照的脱敏可测解析边界。
enum TencentQuoteSnapshotParser {
    static func parse(
        data: Data,
        requested securities: [SecurityID],
        receivedAt: Date
    ) throws -> [Quote] {
        let fieldsBySymbol = try payloadFields(data: data)
        return securities.compactMap { security in
            guard let fields = fieldsBySymbol[security.tencentSymbol] else { return nil }
            return quote(fields: fields, security: security, receivedAt: receivedAt)
        }
    }

    static func payloadFields(data: Data) throws -> [String: TencentSnapshotFields] {
        guard let text = decodeGBK(data) else {
            throw DataSourceError.badResponse("腾讯行情 GBK 解码失败")
        }
        var result: [String: TencentSnapshotFields] = [:]
        for line in text.split(separator: ";") {
            guard let equals = line.firstIndex(of: "="),
                  let variableStart = line.range(of: "v_")?.upperBound else { continue }
            let symbol = String(line[variableStart..<equals])
            let value = line[line.index(after: equals)...]
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"\n "))
            result[symbol] = TencentSnapshotFields(values: value.components(separatedBy: "~"))
        }
        return result
    }

    static func quote(fields: TencentSnapshotFields, security: SecurityID, receivedAt: Date) -> Quote? {
        guard fields.hasCoreSnapshot,
              let lastPrice = fields.number(.lastPrice),
              lastPrice.isFinite,
              lastPrice > 0 else { return nil }
        let isAShare = security.market == .sh || security.market == .sz
        var quote = Quote(security: security, name: fields.text(.name) ?? security.code)
        quote.lastPrice = lastPrice
        quote.prevClose = fields.number(.previousClose)
        quote.open = fields.number(.open)
        quote.high = fields.number(.high)
        quote.low = fields.number(.low)
        quote.amplitude = fields.number(.amplitude)
        if !isAShare && security.isIndex {
            if security.market == .hk {
                quote.amount = fields.number(.amount).map { $0 * 10_000 }
            } else {
                quote.volume = fields.number(.volume)
            }
        } else {
            quote.volume = fields.number(.volume).map { $0 * (isAShare ? 100 : 1) }
            quote.amount = fields.number(.amount).map { $0 * (isAShare ? 10_000 : 1) }
            if security.market != .hk {
                quote.turnoverRate = fields.number(.turnoverRate)
            }
            quote.floatMarketCap = fields.number(.floatMarketCap).map { $0 * 1e8 }
            quote.totalMarketCap = fields.number(.totalMarketCap).map { $0 * 1e8 }
        }
        if isAShare {
            quote.peRatio = fields.number(.dynamicPE) ?? fields.number(.peTTM)
            quote.pbRatio = fields.number(.pbRatio)
        } else if !security.isIndex {
            quote.peRatio = fields.number(.peTTM)
            quote.high52w = fields.number(.high52Week)
            quote.low52w = fields.number(.low52Week)
        }

        let observedAt: Date?
        if let timestamp = fields.text(.observedAt) {
            observedAt = DateFormatter.serverFormat(
                "yyyyMMddHHmmss",
                timeZone: security.market.exchangeTimeZone
            ).date(from: timestamp)
        } else {
            observedAt = nil
        }
        quote.observation = SourceObservation.make(
            source: .tencent,
            observedAt: observedAt,
            receivedAt: receivedAt,
            delay: .bestEffort,
            market: security.market
        )
        return quote
    }

    static func decodeGBK(_ data: Data) -> String? {
        let encoding = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        return String(data: data, encoding: String.Encoding(rawValue: encoding))
    }
}

/// 腾讯财经公开行情接口数据源。
///
/// 特点：主机稳定、响应快、覆盖沪深/港股/美股，日/周/月 K 原生支持前/后复权，
/// A 股实时行情自带买卖五档——是东方财富源的理想备用源，
/// akshare 的部分接口（stock_zh_a_tick_tx 等）同样使用腾讯数据。
///
/// 端点（均经实测验证，2026-07）：
/// - 实时行情+五档: qt.gtimg.cn/q=sh600000（GBK，~ 分隔；A股有五档/港股无盘口/美股仅一档）
/// - 日/周/月K(复权): {ifzq}/appstock/app/fqkline/get；港股复权走专用 hkfqkline
/// - 分钟K(仅A股): {ifzq}/appstock/app/kline/mkline（m1/m5/m15/m30/m60）
/// - 当日分时: {ifzq}/appstock/app/minute/query（A股/港股）；美股 usMinute/query
/// - 五日分时: {ifzq}/appstock/app/day/query（A股/港股；美股无）
/// - 搜索: smartbox.gtimg.cn/s3/?v=2&q=…（GBK，名称为 \\uXXXX 转义）
///
/// {ifzq} 基址：web.ifzq.gtimg.cn 的 kline/mkline 路径会 301 到 web3（部分网络不可达），
/// proxy.finance.qq.com/ifzqgtimg 为官方等价镜像且实测最快最稳，故统一走镜像。
///
/// 不提供：排行/板块/涨停池/新股/F10/资讯/逐笔 → 抛 unsupported，UI 标注。
struct TencentProvider: MarketDataProvider {
    let name = "腾讯财经"

    private static let ifzqBase = "https://proxy.finance.qq.com/ifzqgtimg"

    /// 腾讯符号：sh600000 / sz000001 / hk00700 / usAAPL / 指数 usDJI、hkHSI
    private func symbol(for security: SecurityID) -> String {
        security.tencentSymbol
    }

    /// 美股 K 线/分时端点需要交易所后缀（.OQ 纳斯达克 / .N 纽交所）。
    /// 代码里没有后缀信息时依次尝试；指数用映射符号（usDJI 等）。
    private func usSymbolCandidates(for security: SecurityID) -> [String] {
        if security.isIndex { return [security.tencentSymbol] }
        let code = security.normalizedCode
        if code.contains(".") { return ["us\(code)"] }
        return ["us\(code).OQ", "us\(code).N"]
    }

    // MARK: - 实时行情

    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        guard !securities.isEmpty else { return [] }
        let symbols = securities.map { symbol(for: $0) }.joined(separator: ",")
        let data = try await HTTPClient.get("https://qt.gtimg.cn/q=\(symbols)")
        return try TencentQuoteSnapshotParser.parse(
            data: data,
            requested: securities,
            receivedAt: Date()
        )
    }

    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        let data = try await HTTPClient.get("https://qt.gtimg.cn/q=\(symbol(for: security))")
        let fieldsBySymbol = try TencentQuoteSnapshotParser.payloadFields(data: data)
        guard let fields = fieldsBySymbol[symbol(for: security)],
              let quote = TencentQuoteSnapshotParser.quote(
                fields: fields,
                security: security,
                receivedAt: Date()
              ) else {
            throw DataSourceError.badResponse("腾讯行情字段不足")
        }
        let orderBook = Self.parseOrderBook(
            fields: fields,
            market: security.market,
            receivedAt: quote.observation?.receivedAt ?? Date()
        )
        return (quote, orderBook)
    }

    static func parseOrderBook(
        fields: TencentSnapshotFields,
        market: Market,
        receivedAt: Date = Date()
    ) -> OrderBook? {
        AShareToolkitParsers.parseTencentOrderBook(fields: fields, market: market, receivedAt: receivedAt)
    }

    /// qt.gtimg.cn 字段表（~ 分隔，0-based，实测）：
    /// 0~34 三市场一致：1名称 2代码 3现价 4昨收 5今开 6成交量 30时间 31涨跌 32涨跌% 33最高 34最低
    /// 自 35 起分市场：
    /// - A股: 37成交额(万) 38换手 39PE(TTM) 43振幅 44流通市值(亿) 45总市值(亿) 46市净率 47涨停 48跌停 52PE(动)
    /// - 港/美股: 37成交额(元) 39市盈率 43振幅 44/45市值(亿) 46英文名 48/49=52周最高/最低
    // MARK: - 分时

    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        if days > 1 {
            return try await fiveDayChart(for: security)
        }
        if security.market == .us {
            return try await usMinuteChart(for: security)
        }
        let sym = symbol(for: security)
        let url = "\(Self.ifzqBase)/appstock/app/minute/query?code=\(sym)"
        let json = try await HTTPClient.getJSON(url)
        guard let stock = json.dict("data")?.dict(sym),
              let inner = stock.dict("data"),
              let rows = inner.array("data") as? [String] else {
            throw DataSourceError.badResponse("腾讯分时无数据")
        }
        let dateString = inner.string("date") ?? ""
        let prevClose = Self.prevCloseFromQT(stock, symbol: sym)
        let points = Self.parseMinuteRows(rows, dateString: dateString, market: security.market)
        return MinuteChart(prevClose: prevClose, points: points, market: security.market)
    }

    /// 五日分时（day/query，A股/港股；返回倒序的 5 个交易日对象，各自带昨收 prec）
    private func fiveDayChart(for security: SecurityID) async throws -> MinuteChart {
        guard security.market != .us else {
            throw DataSourceError.unsupported(capability: "美股五日分时", provider: name)
        }
        let sym = symbol(for: security)
        let url = "\(Self.ifzqBase)/appstock/app/day/query?code=\(sym)"
        let json = try await HTTPClient.getJSON(url)
        guard let stock = json.dict("data")?.dict(sym),
              let dayObjects = stock.dictArray("data"), !dayObjects.isEmpty else {
            throw DataSourceError.badResponse("腾讯五日分时无数据")
        }
        return try Self.assembleFiveDayChart(dayObjects: dayObjects, market: security.market)
    }

    /// 倒序交易日 → 正序点列；基准昨收取最早一日的 `prec`。
    static func assembleFiveDayChart(dayObjects: [[String: Any]], market: Market) throws -> MinuteChart {
        guard !dayObjects.isEmpty else {
            throw DataSourceError.badResponse("腾讯五日分时无数据")
        }
        let chronological = dayObjects.reversed()
        var allPoints: [MinutePoint] = []
        for day in chronological {
            guard let rows = day.array("data") as? [String],
                  let date = day.string("date") else { continue }
            allPoints.append(contentsOf: parseMinuteRows(rows, dateString: date, market: market))
        }
        let sanitized = ChartSeriesSanitizer.sanitizeMinutePoints(allPoints)
        guard !sanitized.isEmpty else {
            throw DataSourceError.badResponse("腾讯五日分时无有效点")
        }
        let basePrevClose = chronological.first.flatMap { $0.double("prec") } ?? sanitized.first?.price ?? 0
        return MinuteChart(prevClose: basePrevClose, points: sanitized, market: market)
    }

    /// 美股当日分时（usMinute/query，需交易所后缀；行格式 3 字段无成交额）
    private func usMinuteChart(for security: SecurityID) async throws -> MinuteChart {
        for candidate in usSymbolCandidates(for: security) {
            let url = "\(Self.ifzqBase)/appstock/app/usMinute/query?code=\(candidate)"
            guard let json = try? await HTTPClient.getJSON(url),
                  let stock = json.dict("data")?.dict(candidate),
                  let inner = stock.dict("data"),
                  let rows = inner.array("data") as? [String], rows.count > 1 else { continue }
            let dateString = inner.string("date") ?? ""
            let prevClose = Self.prevCloseFromQT(stock, symbol: candidate)
            let points = Self.parseMinuteRows(rows, dateString: dateString, market: .us)
            return MinuteChart(prevClose: prevClose, points: points, market: .us)
        }
        throw DataSourceError.badResponse("腾讯美股分时无数据")
    }

    /// 行情快照数组第 4 位为昨收
    private static func prevCloseFromQT(_ stock: [String: Any], symbol: String) -> Double {
        if let qt = stock.dict("qt")?.array(symbol),
           qt.count > 4, let prevClose = Double("\(qt[4])") {
            return prevClose
        }
        return 0
    }

    /// 分时行格式: "HHMM 价格 累计成交量 [累计成交额]"（A股量为手、港美股为股；美股无成交额列）
    static func parseMinuteRows(_ rows: [String], dateString: String, market: Market) -> [MinutePoint] {
        let formatter = DateFormatter.serverFormat("yyyyMMdd HHmm", timeZone: market.exchangeTimeZone)
        // A 股累计量单位为手，算均价（元/股）时需 ×100 折成股
        let sharesPerUnit: Double = (market == .sh || market == .sz) ? 100 : 1
        var points: [MinutePoint] = []
        var lastCumVolume = 0.0
        var estimateAmount = 0.0
        var estimateVolume = 0.0
        for row in rows {
            let parts = row.split(separator: " ").map(String.init)
            guard parts.count >= 3,
                  let time = formatter.date(from: "\(dateString) \(parts[0])"),
                  let price = Double(parts[1]), price.isFinite, price > 0,
                  let cumVolume = Double(parts[2]), cumVolume.isFinite else { continue }
            let minuteVolume = max(cumVolume - lastCumVolume, 0)
            lastCumVolume = cumVolume
            // 均价：有累计成交额列（A股/港股）时精确计算，否则按分钟收盘价近似
            let avgPrice: Double?
            if parts.count >= 4, let cumAmount = Double(parts[3]), cumVolume > 0 {
                avgPrice = cumAmount / (cumVolume * sharesPerUnit)
            } else {
                estimateAmount += price * minuteVolume
                estimateVolume += minuteVolume
                avgPrice = estimateVolume > 0 ? estimateAmount / estimateVolume : nil
            }
            // 模型量纲统一为「股」：A 股原始量为手 → ×100
            points.append(MinutePoint(time: time, price: price, avgPrice: avgPrice,
                                      volume: minuteVolume * sharesPerUnit))
        }
        return ChartSeriesSanitizer.sanitizeMinutePoints(points)
    }

    // MARK: - K 线

    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        if period.isIntraday {
            return try await minuteKline(for: security, period: period, count: count)
        }
        let periodName: String
        switch period {
        case .day: periodName = "day"
        case .week: periodName = "week"
        case .month: periodName = "month"
        default: periodName = "day"
        }
        let adjustPrefix: String
        switch adjust {
        case .qfq: adjustPrefix = "qfq"
        case .hfq: adjustPrefix = "hfq"
        case .none: adjustPrefix = ""
        }

        let candidates: [String]
        switch security.market {
        case .sh, .sz:
            candidates = [symbol(for: security)]
        case .hk:
            candidates = [symbol(for: security)]
        case .us:
            candidates = usSymbolCandidates(for: security)
        }
        // 港股复权走专用端点 hkfqkline（fqkline 对港股只返回不复权数据）
        let path = (security.market == .hk && adjust != KLineAdjust.none) ? "hkfqkline" : "fqkline"

        for sym in candidates {
            let url = "\(Self.ifzqBase)/appstock/app/\(path)/get?param=\(sym),\(periodName),,,\(count),\(adjustPrefix)"
            guard let json = try? await HTTPClient.getJSON(url),
                  let stock = json.dict("data")?.dict(sym) else { continue }
            // 复权数据键为 qfqday/hfqweek 等；服务端缺复权数据时回落原始键
            let rows = (stock.array("\(adjustPrefix)\(periodName)") ?? stock.array(periodName)) as? [[Any]]
            if let rows = rows, rows.count > 1 {
                return Self.parseBars(rows: rows, security: security, timeFormat: "yyyy-MM-dd")
            }
        }
        throw DataSourceError.badResponse("腾讯K线无数据")
    }

    /// 分钟K（mkline，实测仅支持 A 股；m1/m5/m15/m30/m60，无 m120）
    private func minuteKline(for security: SecurityID, period: KLinePeriod, count: Int) async throws -> [KLineBar] {
        guard security.market == .sh || security.market == .sz else {
            throw DataSourceError.unsupported(capability: "\(period.rawValue)K线(仅A股)", provider: name)
        }
        let unit: String
        switch period {
        case .min1: unit = "m1"
        case .min5: unit = "m5"
        case .min15: unit = "m15"
        case .min30: unit = "m30"
        case .min60: unit = "m60"
        default:
            throw DataSourceError.unsupported(capability: "\(period.rawValue)K线", provider: name)
        }
        let sym = symbol(for: security)
        let url = "\(Self.ifzqBase)/appstock/app/kline/mkline?param=\(sym),\(unit),,\(count)"
        let json = try await HTTPClient.getJSON(url)
        guard let rows = json.dict("data")?.dict(sym)?.array(unit) as? [[Any]] else {
            throw DataSourceError.badResponse("腾讯分钟K线无数据")
        }
        return Self.parseBars(rows: rows, security: security, timeFormat: "yyyyMMddHHmm")
    }

    /// K线行格式: [日期, 开, 收, 高, 低, 成交量, …]（注意第 2/3 位是 开、收）
    static func parseBars(rows: [[Any]], security: SecurityID, timeFormat: String) -> [KLineBar] {
        let formatter = DateFormatter.serverFormat(timeFormat, timeZone: security.market.exchangeTimeZone)
        let isAShare = security.market == .sh || security.market == .sz
        let bars = rows.compactMap { row -> KLineBar? in
            guard row.count >= 6,
                  let date = formatter.date(from: "\(row[0])"),
                  let open = Double("\(row[1])"), open.isFinite,
                  let close = Double("\(row[2])"), close.isFinite,
                  let high = Double("\(row[3])"), high.isFinite,
                  let low = Double("\(row[4])"), low.isFinite,
                  let volume = Double("\(row[5])"), volume.isFinite else { return nil }
            // A股量为手 → 股；港美股已是股
            return KLineBar(date: date, open: open, high: high, low: low, close: close,
                            volume: volume * (isAShare ? 100 : 1), amount: nil)
        }
        return ChartSeriesSanitizer.sanitizeBars(bars)
    }

    // MARK: - 搜索

    /// 搜索联想（smartbox，GBK；结果以 ^ 分隔，名称为 \uXXXX unicode 转义）
    func search(keyword: String) async throws -> [SearchResult] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? keyword
        let data = try await HTTPClient.get("https://smartbox.gtimg.cn/s3/?v=2&q=\(encoded)&t=all")
        guard let text = TencentQuoteSnapshotParser.decodeGBK(data),
              let eq = text.firstIndex(of: "=") else { return [] }
        let body = text[text.index(after: eq)...]
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"; \n"))
        return body.split(separator: "^").compactMap { entry in
            let parts = entry.split(separator: "~").map(String.init)
            guard parts.count >= 3 else { return nil }
            let market: Market
            switch parts[0] {
            case "sh": market = .sh
            case "sz": market = .sz
            case "hk": market = .hk
            case "us": market = .us
            default: return nil
            }
            // 美股代码带交易所后缀且为小写（aapl.oq）→ 去后缀转大写
            let code = market == .us
                ? (parts[1].split(separator: ".").first.map { String($0).uppercased() } ?? parts[1])
                : parts[1]
            return SearchResult(
                security: SecurityID(market: market, code: code),
                name: Self.unescapeUnicode(parts[2]),
                typeName: parts.count > 4 ? parts[4] : market.displayName)
        }
    }

    /// 解码 smartbox 返回的 \uXXXX 转义中文
    private static func unescapeUnicode(_ text: String) -> String {
        guard text.contains("\\u") else { return text }
        var result = ""
        var rest = Substring(text)
        while let range = rest.range(of: "\\u") {
            result += rest[..<range.lowerBound]
            let hexStart = range.upperBound
            let hexEnd = rest.index(hexStart, offsetBy: 4, limitedBy: rest.endIndex) ?? rest.endIndex
            if let scalar = UInt32(rest[hexStart..<hexEnd], radix: 16),
               let unicode = Unicode.Scalar(scalar) {
                result.append(Character(unicode))
            }
            rest = rest[hexEnd...]
        }
        result += rest
        return result
    }

    // MARK: - 腾讯不提供的能力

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

    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        throw DataSourceError.unsupported(capability: "资讯", provider: name)
    }

    func profile(for security: SecurityID) async throws -> StockProfile {
        throw DataSourceError.unsupported(capability: "F10 个股概况", provider: name)
    }

    func ipoCalendar() async throws -> [IPOItem] {
        throw DataSourceError.unsupported(capability: "新股申购日历", provider: name)
    }

    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
        throw DataSourceError.unsupported(capability: kind.rawValue, provider: name)
    }
}
