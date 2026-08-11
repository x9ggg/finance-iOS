import Foundation

/// 主机健康状态（简易熔断器）。不可达的主机在冷却期内直接走备用源，
/// 避免每次请求都白等超时。
actor HostHealth {
    static let shared = HostHealth()

    private var failedUntil: [String: Date] = [:]

    func markFailed(_ host: String, cooldown: TimeInterval = 300) {
        failedUntil[host] = Date().addingTimeInterval(cooldown)
    }

    func isHealthy(_ host: String) -> Bool {
        (failedUntil[host] ?? .distantPast) < Date()
    }
}

/// 东方财富公开行情接口数据源。
///
/// akshare 的沪深港美股票接口（stock_zh_a_spot_em / stock_zh_a_hist / stock_bid_ask_em /
/// stock_zh_a_hist_min_em / stock_intraday_em / stock_board_industry_name_em /
/// stock_news_em / stock_xgsglb_em / stock_zt_pool_em 等）底层就是调用这些
/// push2.eastmoney.com / push2his / push2ex / datacenter-web 公开 HTTP 端点，
/// 这里用 Swift 直接访问同一批端点，等价于「数据源切换为 akshare」。
///
/// 每个方法的注释都标明了对应的 akshare 函数名，便于对照。
struct EastmoneyProvider: MarketDataProvider {
    let name = "东方财富 (akshare)"

    /// clist/ulist 系列接口的公共字段表
    /// f2 最新价 f3 涨跌幅 f4 涨跌额 f5 成交量(手) f6 成交额 f7 振幅 f8 换手率
    /// f9 市盈率(动) f10 量比 f12 代码 f13 市场 f14 名称 f15 最高 f16 最低
    /// f17 今开 f18 昨收 f20 总市值 f21 流通市值 f23 市净率
    private static let listFields = "f2,f3,f4,f5,f6,f7,f8,f9,f10,f12,f13,f14,f15,f16,f17,f18,f20,f21,f23"

    // MARK: - 行情快照

    /// 批量行情（对应 akshare: stock_zh_a_spot_em 的单票子集，走 ulist.np 接口）。
    /// 美股的交易所前缀不可知（105/106/107），一次带上全部候选 secid，
    /// 服务端只回有效行，按代码归并即可。
    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        guard !securities.isEmpty else { return [] }
        let secidList = securities.flatMap { emSecIDCandidates(for: $0) }
        let secids = secidList.joined(separator: ",")
        let url = "https://push2delay.eastmoney.com/api/qt/ulist.np/get?fltt=2&invt=2&secids=\(secids)&fields=\(Self.listFields)&pn=1&pz=\(secidList.count)&po=1&np=1"
        let json = try await HTTPClient.getJSON(url)
        guard let diff = json.dict("data")?.dictArray("diff") else {
            throw DataSourceError.badResponse("ulist 无 data.diff")
        }
        let parsed = diff.compactMap { Self.parseListQuote($0) }
        // 按请求顺序返回
        let map = Dictionary(uniqueKeysWithValues: parsed.map { ($0.security.id, $0) })
        return securities.compactMap { map[$0.id] }
    }

    /// 个股详细快照 + 五档盘口（对应 akshare: stock_bid_ask_em）
    ///
    /// ⚠️ 东财未鉴权访问会被 302 到 push2delay 延迟主机，该主机不返回五档字段，
    /// 因此沪深 A 股的五档改从新浪 hq.sinajs.cn 获取（akshare stock_zh_a_spot 同源）；
    /// 港股/美股无公开五档数据源，盘口返回 nil，由 UI 标注「无数据源」。
    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        // f43 最新 f44 最高 f45 最低 f46 今开 f47 成交量 f48 成交额 f50 量比
        // f57 代码 f58 名称 f60 昨收 f71 均价 f116 总市值 f117 流通市值
        // f162 市盈(动) f167 市净率 f168 换手率 f171 振幅
        // 五档: 卖五~卖一 f31/f32…f39/f40，买一~买五 f19/f20…f11/f12
        let fields = "f43,f44,f45,f46,f47,f48,f50,f57,f58,f60,f71,f116,f117,f162,f167,f168,f171," +
            "f31,f32,f33,f34,f35,f36,f37,f38,f39,f40,f19,f20,f17,f18,f15,f16,f13,f14,f11,f12"
        let d = try await stockGetData(for: security, fields: fields)
        let quote = try Self.parseDetailQuote(d, security: security, receivedAt: Date())

        var orderBook = Self.parseOrderBook(d, market: security.market, receivedAt: Date())
        // 延迟主机不给五档时，沪深 A 股回退到新浪源
        if orderBook == nil, security.market == .sh || security.market == .sz, !security.isIndex {
            orderBook = try? await sinaOrderBook(for: security)
        }
        return (quote, orderBook)
    }

    /// 脱敏 fixture 可直接覆盖的标准化边界；网络地址和鉴权信息不进入测试。
    static func parseDetailQuote(
        _ d: [String: Any],
        security: SecurityID,
        receivedAt: Date
    ) throws -> Quote {
        guard let lastPrice = d.double("f43"), lastPrice.isFinite, lastPrice > 0 else {
            throw DataSourceError.badResponse("东财快照缺少有效最新价")
        }
        var quote = Quote(security: security, name: d.string("f58") ?? security.code)
        quote.lastPrice = lastPrice
        quote.high = d.double("f44")
        quote.low = d.double("f45")
        quote.open = d.double("f46")
        // f47 单位：A股为手（→股 ×100）；港美股本身即股（实测 f48/f47≈现价）
        quote.volume = d.double("f47").map { $0 * Self.sharesPerVolumeUnit(security.market) }
        quote.amount = d.double("f48")
        quote.volumeRatio = d.double("f50")
        quote.prevClose = d.double("f60")
        quote.totalMarketCap = d.double("f116")
        quote.floatMarketCap = d.double("f117")
        quote.peRatio = d.double("f162")
        quote.pbRatio = d.double("f167")
        quote.turnoverRate = d.double("f168")
        quote.amplitude = d.double("f171")
        quote.observation = Self.observation(for: security.market, receivedAt: receivedAt)
        return quote
    }

    /// 成交量字段的股数换算：A股行情接口按手，港美股按股
    static func sharesPerVolumeUnit(_ market: Market) -> Double {
        (market == .sh || market == .sz) ? 100 : 1
    }

    /// 东财 secid 候选：
    /// - 美股个股的交易所前缀（105 纳斯达克/106 纽交所/107 美交所）在列表/搜索解析时
    ///   被折叠为 .us，请求时依次探测；
    /// - 港股指数分布在市场 100（HSI/HSCEI）与 124（HSTECH），两个都试；
    /// - 美股指数（emSecID 已映射到 100.DJIA 等）与其余市场只有唯一 secid。
    private func emSecIDCandidates(for security: SecurityID) -> [String] {
        switch security.market {
        case .us where !security.isIndex:
            let code = security.normalizedCode
            return ["105.\(code)", "106.\(code)", "107.\(code)"]
        case .hk where security.isIndex:
            let code = security.normalizedCode
            return ["100.\(code)", "124.\(code)"]
        default:
            return [security.emSecID]
        }
    }

    /// stock/get 带美股交易所前缀探测：data 为 null 时尝试下一个前缀
    private func stockGetData(for security: SecurityID, fields: String) async throws -> [String: Any] {
        var lastError: Error = DataSourceError.badResponse("stock/get 无 data")
        for secid in emSecIDCandidates(for: security) {
            let url = "https://push2delay.eastmoney.com/api/qt/stock/get?fltt=2&invt=2&secid=\(secid)&fields=\(fields)"
            do {
                let json = try await HTTPClient.getJSON(url)
                if let d = json.dict("data"), !d.isEmpty {
                    return d
                }
                lastError = DataSourceError.badResponse("stock/get 无 data")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// 新浪实时行情（GBK 编码），取买卖五档。
    /// akshare 的 stock_zh_a_spot（新浪源）即此接口。
    private func sinaOrderBook(for security: SecurityID) async throws -> OrderBook? {
        let symbol = "\(security.market.rawValue)\(security.code)"
        guard let url = URL(string: "https://hq.sinajs.cn/list=\(symbol)") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://finance.sina.com.cn", forHTTPHeaderField: "Referer")
        let (data, _) = try await HTTPClient.session.data(for: request)
        let gbk = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        guard let text = String(data: data, encoding: String.Encoding(rawValue: gbk)),
              let start = text.firstIndex(of: "\""),
              let end = text.lastIndex(of: "\""), start < end else { return nil }
        // 字段: 0名称 1开 2昨收 3现价 4高 5低 6买一 7卖一 8量 9额
        //       10买一量 11买一价 … 18买五量 19买五价, 20卖一量 21卖一价 … 28卖五量 29卖五价
        let parts = text[text.index(after: start)..<end].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        return Self.parseSinaOrderBookFields(parts, market: security.market, receivedAt: Date())
    }

    // MARK: - 走势图

    /// 分时（对应 akshare: stock_zh_a_hist_min_em 的 1 分钟档，走 trends2 接口）。
    /// days=1 表示当日，days=5 表示五日。
    /// ⚠️ 实测 push2delay 延迟主机忽略 ndays 参数（恒返回最近 1 个交易日），
    /// 五日分时由上层 `ResilientMarketDataProvider` 路由到腾讯/Yahoo，适配器内不再直连其它 Provider。
    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        if days > 1 {
            throw DataSourceError.unsupported(capability: "五日分时", provider: name)
        }
        var data: [String: Any]?
        for secid in emSecIDCandidates(for: security) {
            let url = "https://push2delay.eastmoney.com/api/qt/stock/trends2/get?fields1=f1,f2,f3,f4,f5,f6,f7,f8,f9,f10,f11,f12,f13&fields2=f51,f52,f53,f54,f55,f56,f57,f58&iscr=0&ndays=\(days)&secid=\(secid)"
            if let json = try? await HTTPClient.getJSON(url),
               let candidate = json.dict("data"), candidate.array("trends") != nil {
                data = candidate
                break
            }
        }
        guard let d = data, let trends = d.array("trends") as? [String] else {
            throw DataSourceError.badResponse("trends2 无数据")
        }
        let prevClose = d.double("prePrice") ?? d.double("preClose") ?? 0
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm", timeZone: Self.exchangeTimeZone(for: security.market))

        var points: [MinutePoint] = []
        points.reserveCapacity(trends.count)
        for line in trends {
            // 格式: "2026-07-24 09:30,开,现价,最高,最低,成交量,成交额,均价"
            let parts = line.split(separator: ",").map(String.init)
            guard parts.count >= 8,
                  let time = formatter.date(from: parts[0]),
                  let price = Double(parts[2]) else { continue }
            // 均价列可能为 0 占位（如港股指数首行），按无效处理，否则会拉爆图表 y 轴
            let avgPrice = Double(parts[7]).flatMap { $0 > 0 ? $0 : nil }
            points.append(MinutePoint(
                time: time,
                price: price,
                avgPrice: avgPrice,
                // trends2 的 A 股成交量单位为手 → 股（实测 成交额/(量×100)≈价）；港美股为股
                volume: (Double(parts[5]) ?? 0) * Self.sharesPerVolumeUnit(security.market)))
        }
        return MinuteChart(prevClose: prevClose, points: points, market: security.market)
    }

    /// K 线（对应 akshare: stock_zh_a_hist / stock_zh_a_hist_min_em，走 kline 接口）。
    /// push2his 历史行情主机偶发不可达时：A 股可降级到同适配器内的新浪公开 K 线；
    /// 跨 Provider（腾讯/Yahoo）回退由上层 `ResilientMarketDataProvider` 负责，避免锁源时混源。
    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        if await !HostHealth.shared.isHealthy("push2his") {
            return try await fallbackKline(for: security, period: period, count: count, adjust: adjust)
        }
        do {
            return try await eastmoneyKline(for: security, period: period, count: count, adjust: adjust)
        } catch {
            // 只有网络层错误（超时/不可达）才熔断主机；
            // 单票 data:null 之类的解析失败不代表主机故障，只对本次请求走回退
            if case DataSourceError.network = error {
                await HostHealth.shared.markFailed("push2his")
            }
            return try await fallbackKline(for: security, period: period, count: count, adjust: adjust)
        }
    }

    private func fallbackKline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        _ = adjust
        switch security.market {
        case .sh, .sz:
            // 同适配器内的公开备用源（新浪），不是独立 Provider 锁源路径。
            return try await sinaKline(for: security, period: period, count: count)
        case .hk, .us:
            throw DataSourceError.badResponse("东方财富 K 线主机不可达；上层路由可回退腾讯/Yahoo")
        }
    }

    private func eastmoneyKline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        let klt: String
        switch period {
        case .day: klt = "101"
        case .week: klt = "102"
        case .month: klt = "103"
        case .min1: klt = "1"
        case .min5: klt = "5"
        case .min15: klt = "15"
        case .min30: klt = "30"
        case .min60: klt = "60"
        case .min120: klt = "120"
        }
        let fqt: String
        switch adjust {
        case .none: fqt = "0"
        case .qfq: fqt = "1"
        case .hfq: fqt = "2"
        }
        // 1 分钟线只有当日数据，延迟主机也提供（且更稳）；其余周期走历史主机 push2his
        let host = (period == .min1) ? "push2delay.eastmoney.com" : "push2his.eastmoney.com"
        var data: [String: Any]?
        var networkError: Error?
        for secid in emSecIDCandidates(for: security) {
            let url = "https://\(host)/api/qt/stock/kline/get?fields1=f1,f2,f3,f4,f5,f6&fields2=f51,f52,f53,f54,f55,f56,f57&klt=\(klt)&fqt=\(fqt)&secid=\(secid)&beg=0&end=20500101&lmt=\(count)"
            do {
                // push2his 主机偶发不可达，用短超时尽快触发回退
                let json = try await HTTPClient.getJSON(url, timeout: 5)
                if let candidate = json.dict("data"), candidate.array("klines") != nil {
                    data = candidate
                    break
                }
            } catch {
                networkError = error
                break // 网络层错误没必要换前缀重试
            }
        }
        if let networkError = networkError { throw networkError }
        guard let d = data, let klines = d.array("klines") as? [String] else {
            throw DataSourceError.badResponse("kline 无数据")
        }
        let dayFormatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: Self.exchangeTimeZone(for: security.market))
        let minuteFormatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm", timeZone: Self.exchangeTimeZone(for: security.market))

        var bars: [KLineBar] = []
        bars.reserveCapacity(klines.count)
        for line in klines {
            // 格式: "日期,开,收,高,低,成交量,成交额"
            let parts = line.split(separator: ",").map(String.init)
            guard parts.count >= 7,
                  let date = dayFormatter.date(from: parts[0]) ?? minuteFormatter.date(from: parts[0]),
                  let open = Double(parts[1]), let close = Double(parts[2]),
                  let high = Double(parts[3]), let low = Double(parts[4]) else { continue }
            bars.append(KLineBar(
                date: date, open: open, high: high, low: low, close: close,
                // kline 的 A 股成交量单位为手 → 股（与腾讯/新浪回退源的量纲对齐）；港美股为股
                volume: (Double(parts[5]) ?? 0) * Self.sharesPerVolumeUnit(security.market),
                amount: Double(parts[6])))
        }
        return bars
    }

    /// 新浪 K 线备用源（akshare stock_zh_a_daily / stock_zh_a_minute 同源接口，不复权）
    private func sinaKline(for security: SecurityID, period: KLinePeriod, count: Int) async throws -> [KLineBar] {
        let scale: String
        switch period {
        case .day: scale = "240"
        case .week: scale = "1200"
        case .month: scale = "7200"
        case .min5: scale = "5"
        case .min15: scale = "15"
        case .min30: scale = "30"
        case .min60: scale = "60"
        case .min1, .min120:
            // 新浪无 1 分钟/120 分钟档
            throw DataSourceError.unsupported(capability: "\(period.rawValue)K线(新浪备用源)", provider: name)
        }
        let symbol = "\(security.market.rawValue)\(security.code)"
        let urlString = "https://quotes.sina.cn/cn/api/jsonp_v2.php/var_/CN_MarketDataService.getKLineData?symbol=\(symbol)&scale=\(scale)&ma=no&datalen=\(count)"
        guard let url = URL(string: urlString) else {
            throw DataSourceError.badResponse("非法 URL")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://finance.sina.com.cn", forHTTPHeaderField: "Referer")
        let (data, _) = try await HTTPClient.session.data(for: request)
        // 响应为 jsonp: var_([...]); 截取中括号内的 JSON 数组
        guard let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "["),
              let end = text.lastIndex(of: "]"),
              let rows = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [[String: Any]] else {
            throw DataSourceError.badResponse("新浪K线解析失败")
        }
        let dayFormatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: Self.exchangeTimeZone(for: security.market))
        let minuteFormatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: Self.exchangeTimeZone(for: security.market))

        return rows.compactMap { row in
            guard let day = row.string("day"),
                  let date = dayFormatter.date(from: day) ?? minuteFormatter.date(from: day),
                  let open = row.double("open"), let close = row.double("close"),
                  let high = row.double("high"), let low = row.double("low") else { return nil }
            return KLineBar(date: date, open: open, high: high, low: low, close: close,
                            volume: row.double("volume") ?? 0, amount: row.double("amount"))
        }
    }

    /// 逐笔成交（对应 akshare: stock_intraday_em，走 details 接口，取最近 N 笔）
    func tickTrades(for security: SecurityID) async throws -> [TickTrade] {
        guard security.market == .sh || security.market == .sz, !security.isIndex else {
            throw DataSourceError.unsupported(capability: "逐笔成交明细", provider: name)
        }
        var data: [String: Any]?
        for secid in emSecIDCandidates(for: security) {
            let url = "https://push2delay.eastmoney.com/api/qt/stock/details/get?fields1=f1,f2,f3,f4&fields2=f51,f52,f53,f54,f55&pos=-60&secid=\(secid)"
            if let json = try? await HTTPClient.getJSON(url),
               let candidate = json.dict("data"), candidate.array("details") != nil {
                data = candidate
                break
            }
        }
        guard let d = data, let details = d.array("details") as? [String] else {
            throw DataSourceError.badResponse("details 无数据")
        }
        return try Self.parseTickTrades(details: details, market: security.market)
    }

    // MARK: - 排行 / 板块

    /// 排行榜（对应 akshare: stock_zh_a_spot_em / stock_hk_spot_em / stock_us_spot_em，走 clist 接口按字段排序）
    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        let fs: String
        switch scope {
        case .shsz: fs = "m:0+t:6,m:0+t:80,m:1+t:2,m:1+t:23"
        case .sh: fs = "m:1+t:2,m:1+t:23"
        case .sz: fs = "m:0+t:6,m:0+t:80"
        case .hk: fs = "m:128+t:3,m:128+t:4,m:128+t:1,m:128+t:2"
        case .us: fs = "m:105,m:106,m:107"
        }
        let sort = EastmoneyDiscoverySupport.rankingSort(for: type)
        let url = "https://push2delay.eastmoney.com/api/qt/clist/get?pn=1&pz=\(count)&po=\(sort.ascending ? 0 : 1)&np=1&fltt=2&invt=2&fid=\(sort.field)&fs=\(fs)&fields=\(Self.listFields)"
        let json = try await HTTPClient.getJSON(url)
        guard let diff = json.dict("data")?.dictArray("diff") else {
            throw DataSourceError.badResponse("clist 无 data.diff")
        }
        return diff.compactMap { Self.parseListQuote($0) }
    }

    /// 板块列表（对应 akshare: stock_board_industry_name_em / stock_board_concept_name_em）
    func boards(kind: BoardKind) async throws -> [BoardItem] {
        let fs: String
        switch kind {
        case .industry: fs = "m:90+t:2+f:!50"
        case .concept: fs = "m:90+t:3+f:!50"
        case .region: fs = "m:90+t:1+f:!50"
        }
        // f128 领涨股名称 f136 领涨股涨跌幅
        let url = "https://push2delay.eastmoney.com/api/qt/clist/get?pn=1&pz=100&po=1&np=1&fltt=2&invt=2&fid=f3&fs=\(fs)&fields=f2,f3,f12,f14,f20,f128,f136"
        let json = try await HTTPClient.getJSON(url)
        guard let diff = json.dict("data")?.dictArray("diff") else {
            throw DataSourceError.badResponse("clist(板块) 无 data.diff")
        }
        return diff.compactMap { d in
            guard let code = d.string("f12"), let name = d.string("f14") else { return nil }
            return BoardItem(
                code: code, name: name,
                changePercent: d.double("f3"),
                totalMarketCap: d.double("f20"),
                leaderName: d.string("f128"),
                leaderChangePercent: d.double("f136"))
        }
    }

    /// 板块成分股（对应 akshare: stock_board_industry_cons_em）
    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
        let url = "https://push2delay.eastmoney.com/api/qt/clist/get?pn=1&pz=\(count)&po=1&np=1&fltt=2&invt=2&fid=f3&fs=b:\(boardCode)+f:!50&fields=\(Self.listFields)"
        let json = try await HTTPClient.getJSON(url)
        guard let diff = json.dict("data")?.dictArray("diff") else {
            throw DataSourceError.badResponse("clist(成分股) 无 data.diff")
        }
        return diff.compactMap { Self.parseListQuote($0) }
    }

    // MARK: - 搜索

    /// 证券搜索联想（东财 suggest 接口；akshare 无直接对应函数，属同一公开服务）
    func search(keyword: String) async throws -> [SearchResult] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? keyword
        let url = "https://searchapi.eastmoney.com/api/suggest/get?input=\(encoded)&type=14&count=20"
        let json = try await HTTPClient.getJSON(url)
        guard let items = json.dict("QuotationCodeTable")?.dictArray("Data") else {
            return []
        }
        return items.compactMap { d in
            guard let code = d.string("Code"),
                  let name = d.string("Name"),
                  let quoteID = d.string("QuoteID") else { return nil }
            // QuoteID 形如 "1.600000"，前缀即东财市场号
            let marketPrefix = quoteID.split(separator: ".").first.map(String.init) ?? ""
            let market: Market
            var normalizedCode = code
            switch marketPrefix {
            case "1": market = .sh
            case "0": market = .sz
            case "116": market = .hk
            case "105", "106", "107": market = .us
            case "100", "124":
                // 全球/港股指数：归一回内部规范标识（恒生指数/道琼斯等可被搜到）
                if let mapped = SecurityID.emIndexCodeMap[code.uppercased()] {
                    normalizedCode = mapped.code
                    market = mapped.market
                } else {
                    market = .hk
                }
            default: return nil // 期货/外汇等暂不支持
            }
            return SearchResult(
                security: SecurityID(market: market, code: normalizedCode),
                name: name,
                typeName: d.string("SecurityTypeName") ?? market.displayName)
        }
    }

    // MARK: - 资讯

    /// 资讯。个股新闻对应 akshare: stock_news_em；全局要闻对应 akshare: stock_info_global_em。
    /// 个股新闻主机不可达时向上抛出，由 `ResilientMarketDataProvider` 回退 Yahoo，避免适配器内直连其它 Provider。
    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        guard let security = security else {
            return try await globalNews(count: count)
        }
        if await !HostHealth.shared.isHealthy("search-api-web") {
            throw DataSourceError.badResponse("东方财富个股新闻主机熔断中")
        }
        do {
            return try await stockNews(code: security.code, count: count)
        } catch {
            // 同 kline：仅网络层错误熔断主机
            if case DataSourceError.network = error {
                await HostHealth.shared.markFailed("search-api-web")
            }
            throw error
        }
    }

    private func globalNews(count: Int, column: String = "350") async throws -> [NewsItem] {
        let url = "https://np-listapi.eastmoney.com/comm/web/getNewsByColumns?client=web&biz=web_news&column=\(column)&order=1&needInteractData=0&page_index=1&page_size=\(count)&fields=code,showTime,title,mediaName,summary,url,uniqueUrl&types=1,20&req_trace=finance_app"
        let json = try await HTTPClient.getJSON(url)
        guard let list = json.dict("data")?.dictArray("list") else {
            throw DataSourceError.badResponse("要闻列表为空")
        }
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        return list.compactMap { d in
            guard let title = d.string("title") else { return nil }
            let link = d.string("uniqueUrl") ?? d.string("url")
            return NewsItem(
                id: d.string("code") ?? title,
                title: title,
                summary: d.string("summary"),
                source: d.string("mediaName"),
                publishedAt: d.string("showTime").flatMap { formatter.date(from: $0) },
                url: link.flatMap { URL(string: $0) })
        }
    }

    private func stockNews(code: String, count: Int) async throws -> [NewsItem] {
        let param = """
        {"uid":"","keyword":"\(code)","type":["cmsArticleWebOld"],"client":"web","clientType":"web","clientVersion":"curr","param":{"cmsArticleWebOld":{"searchScope":"default","sort":"default","pageIndex":1,"pageSize":\(count),"preTag":"","postTag":""}}}
        """
        let encoded = param.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? param
        let url = "https://search-api-web.eastmoney.com/search/jsonp?cb=x&param=\(encoded)"
        let data = try await HTTPClient.get(url)
        // 剥掉 jsonp 包装 x({...})
        guard let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              let obj = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any],
              let items = obj.dict("result")?.dictArray("cmsArticleWebOld") else {
            throw DataSourceError.badResponse("个股新闻解析失败")
        }
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        return items.compactMap { d in
            guard let title = d.string("title") else { return nil }
            return NewsItem(
                id: d.string("code") ?? title,
                title: title,
                summary: d.string("content"),
                source: d.string("mediaName"),
                publishedAt: d.string("date").flatMap { formatter.date(from: $0) },
                url: d.string("url").flatMap { URL(string: $0) })
        }
    }

    // MARK: - F10

    /// 个股概况（对应 akshare: stock_individual_info_em，走 stock/get 接口的基本面字段）
    /// ⚠️ 仅提供概况级数据；财务报表全表、股东明细、分红送配等深度 F10 数据缺少
    /// 稳定公开接口，见 README「数据源缺失清单」。
    func profile(for security: SecurityID) async throws -> StockProfile {
        guard MarketExtendedCapability.companyProfile.isAvailable(on: security.market) else {
            throw DataSourceError.unsupported(capability: MarketExtendedCapability.companyProfile.unavailableReasonKey, provider: name)
        }
        let fields = "f57,f58,f127,f189,f84,f85,f116,f117,f55,f92,f173,f183,f184,f105,f185"
        let d = try await stockGetData(for: security, fields: fields)
        return EastmoneyCapitalParser.parseProfile(d)
    }

    // MARK: - 新股 / 涨停

    /// 新股申购日历（对应 akshare: stock_xgsglb_em，走 datacenter RPTA_APP_IPOAPPLY 报表）
    func ipoCalendar() async throws -> [IPOItem] {
        let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?sortColumns=APPLY_DATE,SECURITY_CODE&sortTypes=-1,-1&pageSize=50&pageNumber=1&reportName=RPTA_APP_IPOAPPLY&columns=ALL&quoteColumns=&source=WEB&client=WEB"
        let json = try await HTTPClient.getJSON(url)
        guard let rows = json.dict("result")?.dictArray("data") else {
            throw DataSourceError.badResponse("新股日历无数据")
        }
        return Self.parseIPOCalendarRows(rows, receivedAt: Date())
    }

    /// 股池：涨停/炸板/跌停/强势（对应 akshare: stock_zt_pool_em / stock_zt_pool_zbgc_em /
    /// stock_zt_pool_dtgc_em / stock_zt_pool_strong_em，走 push2ex 接口）。
    /// ⚠️ 必须带 sort 参数（缺省会返回 rc:102），且各池支持的排序字段不同（实测值）。
    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
        let endpoint: String
        let sort: String
        switch kind {
        case .limitUp: endpoint = "getTopicZTPool"; sort = "fbt%3Aasc"
        case .broken: endpoint = "getTopicZBPool"; sort = "fbt%3Aasc"
        case .limitDown: endpoint = "getTopicDTPool"; sort = "fund%3Aasc"
        case .strong: endpoint = "getTopicQSPool"; sort = "zdp%3Adesc"
        }
        let dateFormatter = DateFormatter.serverFormat("yyyyMMdd", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        let today = dateFormatter.string(from: Date())
        let url = "https://push2ex.eastmoney.com/\(endpoint)?ut=7eea3edcaed734bea9cbfc24409ed989&dpt=wz.ztzt&Pageindex=0&pagesize=170&sort=\(sort)&date=\(today)"
        let json = try await HTTPClient.getJSON(url)
        guard let pool = json.dict("data")?.dictArray("pool") else {
            // 非交易日无数据，返回空列表由 UI 展示占位
            return []
        }
        return Self.parseStockPoolItems(pool, receivedAt: Date())
    }

    // MARK: - 涨跌统计

    /// 市场涨跌统计：拉取全市场 A 股涨跌幅后本地汇总。
    /// ⚠️ 实测 clist 每页硬上限 100 条（pz 传再大也只回 100），需按 pn 翻页拉全市场
    /// （约 56 页），限并发分批请求后聚合，结果缓存 30s（CachedDataProvider）。
    func marketBreadth() async throws -> MarketBreadth {
        @Sendable func pageURL(_ page: Int) -> String {
            "https://push2delay.eastmoney.com/api/qt/clist/get?pn=\(page)&pz=100&po=1&np=1&fltt=2&invt=2&fid=f3&fs=m:0+t:6,m:0+t:80,m:1+t:2,m:1+t:23&fields=f3,f12"
        }
        // 第一页拿 total 定页数
        let first = try await HTTPClient.getJSON(pageURL(1))
        guard let data = first.dict("data"), let firstDiff = data.dictArray("diff") else {
            throw DataSourceError.badResponse("clist(全市场) 无 data.diff")
        }
        let total = data.int("total") ?? firstDiff.count
        let pageCount = min((total + 99) / 100, 60)

        var allRows = firstDiff
        // 其余页限并发 8 拉取（失败页跳过，统计口径按实际取到的行数）
        var page = 2
        while page <= pageCount {
            let batch = Array(page...min(page + 7, pageCount))
            let results = await withTaskGroup(of: [[String: Any]].self) { group -> [[[String: Any]]] in
                for p in batch {
                    group.addTask {
                        let json = try? await HTTPClient.getJSON(pageURL(p))
                        return json?.dict("data")?.dictArray("diff") ?? []
                    }
                }
                var collected: [[[String: Any]]] = []
                for await rows in group { collected.append(rows) }
                return collected
            }
            for rows in results { allRows.append(contentsOf: rows) }
            page += 8
        }

        return Self.aggregateMarketBreadth(rows: allRows, receivedAt: Date())
    }

    // MARK: - 资金流向

    /// 个股当日资金流（对应 akshare: stock_individual_fund_flow，走 fflow/kline 接口）。
    /// klines 每行: "时间,主力,小单,中单,大单,超大单"(净流入累计额)。
    func fundFlow(for security: SecurityID) async throws -> FundFlowToday {
        guard MarketExtendedCapability.stockFundFlow.isAvailable(on: security.market) else {
            throw DataSourceError.unsupported(capability: MarketExtendedCapability.stockFundFlow.unavailableReasonKey, provider: name)
        }
        let url = "https://push2delay.eastmoney.com/api/qt/stock/fflow/kline/get?lmt=0&klt=1&fields1=f1,f2,f3,f7&fields2=f51,f52,f53,f54,f55,f56&secid=\(security.emSecID)"
        let json = try await HTTPClient.getJSON(url)
        guard let d = json.dict("data"), let klines = d.array("klines") as? [String] else {
            throw DataSourceError.badResponse("fflow 无数据")
        }
        return try EastmoneyCapitalParser.parseFundFlow(klines: klines, receivedAt: Date())
    }

    /// 主力资金流排行（对应 akshare: stock_individual_fund_flow_rank，走 clist fid=f62）。
    /// f62 主力净额 f184 主力净占比
    func fundFlowRanking(count: Int) async throws -> [FundFlowRankItem] {
        let url = "https://push2delay.eastmoney.com/api/qt/clist/get?pn=1&pz=\(count)&po=1&np=1&fltt=2&invt=2&fid=f62&fs=m:0+t:6,m:0+t:80,m:1+t:2,m:1+t:23&fields=f2,f3,f12,f13,f14,f62,f184"
        let json = try await HTTPClient.getJSON(url)
        guard let diff = json.dict("data")?.dictArray("diff") else {
            throw DataSourceError.badResponse("clist(资金流) 无 data.diff")
        }
        return EastmoneyCapitalParser.parseFundFlowRanking(diff: diff)
    }

    // MARK: - 数据中心报表（datacenter-web，与新股日历同一网关）

    private func datacenterRows(reportName: String, filter: String? = nil,
                                sortColumns: String, sortTypes: String,
                                pageSize: Int, columns: String = "ALL",
                                quoteColumns: String? = nil) async throws -> [[String: Any]] {
        var url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=\(reportName)&columns=\(columns)&sortColumns=\(sortColumns)&sortTypes=\(sortTypes)&pageSize=\(pageSize)&pageNumber=1&source=WEB&client=WEB"
        if let filter = filter,
           let encoded = filter.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            url += "&filter=\(encoded)"
        }
        if let quoteColumns = quoteColumns {
            // quoteColumns 让服务端把实时行情合并进报表行（需配 quoteType=0）
            url += "&quoteColumns=\(quoteColumns)&quoteType=0"
        }
        let json = try await HTTPClient.getJSON(url)
        guard let rows = json.dict("result")?.dictArray("data") else {
            throw DataSourceError.badResponse("\(reportName) 无数据")
        }
        return rows
    }

    private func secucode(for security: SecurityID) -> String {
        "\(security.code).\(security.market.rawValue.uppercased())"
    }

    /// 龙虎榜（对应 akshare: stock_lhb_detail_em，RPT_DAILYBILLBOARD_DETAILSNEW 报表）
    func dragonTiger(count: Int) async throws -> [DragonTigerItem] {
        let rows = try await datacenterRows(
            reportName: "RPT_DAILYBILLBOARD_DETAILSNEW",
            sortColumns: "TRADE_DATE,SECURITY_CODE", sortTypes: "-1,1", pageSize: count)
        return EastmoneyCapitalParser.parseDragonTiger(rows: rows)
    }

    func topHolders(for security: SecurityID) async throws -> [HolderItem] {
        guard MarketExtendedCapability.deepF10.isAvailable(on: security.market) else {
            throw DataSourceError.unsupported(capability: MarketExtendedCapability.deepF10.unavailableReasonKey, provider: name)
        }
        let rows = try await datacenterRows(
            reportName: "RPT_F10_EH_FREEHOLDERS",
            filter: "(SECUCODE=\"\(secucode(for: security))\")(IS_MAX_REPORTDATE=\"1\")",
            sortColumns: "HOLDER_RANK", sortTypes: "1", pageSize: 10)
        return EastmoneyCapitalParser.parseHolders(rows: rows)
    }

    func dividends(for security: SecurityID) async throws -> [DividendItem] {
        guard MarketExtendedCapability.deepF10.isAvailable(on: security.market) else {
            throw DataSourceError.unsupported(capability: MarketExtendedCapability.deepF10.unavailableReasonKey, provider: name)
        }
        let rows = try await datacenterRows(
            reportName: "RPT_SHAREBONUS_DET",
            filter: "(SECUCODE=\"\(secucode(for: security))\")",
            sortColumns: "EX_DIVIDEND_DATE", sortTypes: "-1", pageSize: 20)
        return EastmoneyCapitalParser.parseDividends(rows: rows)
    }

    func financialHistory(for security: SecurityID) async throws -> [FinancialPeriodItem] {
        guard MarketExtendedCapability.deepF10.isAvailable(on: security.market) else {
            throw DataSourceError.unsupported(capability: MarketExtendedCapability.deepF10.unavailableReasonKey, provider: name)
        }
        let rows = try await datacenterRows(
            reportName: "RPT_F10_FINANCE_MAINFINADATA",
            filter: "(SECUCODE=\"\(secucode(for: security))\")",
            sortColumns: "REPORT_DATE", sortTypes: "-1", pageSize: 8,
            columns: "APP_F10_MAINFINADATA")
        return EastmoneyCapitalParser.parseFinancialHistory(rows: rows)
    }

    func convertibleBonds(count: Int) async throws -> [ConvertibleBond] {
        let quoteColumns = "f2~01~CONVERT_STOCK_CODE~CONVERT_STOCK_PRICE," +
            "f235~10~SECURITY_CODE~TRANSFER_PRICE," +
            "f236~10~SECURITY_CODE~TRANSFER_VALUE," +
            "f2~10~SECURITY_CODE~CURRENT_BOND_PRICE," +
            "f237~10~SECURITY_CODE~TRANSFER_PREMIUM_RATIO," +
            "f3~10~SECURITY_CODE~BOND_CHANGE_RATE"
        let rows = try await datacenterRows(
            reportName: "RPT_BOND_CB_LIST",
            sortColumns: "PUBLIC_START_DATE", sortTypes: "-1", pageSize: count,
            quoteColumns: quoteColumns)
        return EastmoneyCapitalParser.parseConvertibleBonds(rows: rows)
    }

    func ahComparison(count: Int) async throws -> [AHPair] {
        let url = "https://push2delay.eastmoney.com/api/qt/clist/get?pn=1&pz=\(min(count, 100))&po=1&np=1&fltt=2&invt=2&fid=f3&fs=b:DLMK0101&fields=f12,f14,f2,f3,f186,f187,f188,f191,f192,f193"
        let json = try await HTTPClient.getJSON(url)
        guard let diff = json.dict("data")?.dictArray("diff") else {
            throw DataSourceError.badResponse("clist(AH) 无 data.diff")
        }
        return EastmoneyCapitalParser.parseAHComparison(diff: diff)
    }

    /// 沪深港通资金概览（kamt/get，单位万元 → 元）。
    /// ⚠️ 2024-08 后北向净买入停止披露（相关字段为额度哨兵值），北向仅取当日总成交额；
    /// 南向仍有买卖/净买入与历史累计。
    func hsgtSummary() async throws -> HSGTSummary {
        let url = "https://push2delay.eastmoney.com/api/qt/kamt/get?fields1=f1,f2,f3,f4&fields2=f51,f52,f53,f54,f55,f56,f57,f58,f59,f60,f61,f62,f63,f64,f65,f66"
        let json = try await HTTPClient.getJSON(url)
        guard let d = json.dict("data") else {
            throw DataSourceError.badResponse("kamt 无 data")
        }
        return Self.parseHSGTSummary(d, receivedAt: Date())
    }

    // MARK: - 资讯频道

    /// 资讯频道流：要闻/公司/环球/策略走 getNewsByColumns 的对应 column（实测有效频道：
    /// 350 要闻、354 上市公司、356 国际经济、405 券商策略）；7×24 走 getFastNewsList。
    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem] {
        if let column = channel.emColumn {
            return try await globalNews(count: count, column: column)
        }
        // 7×24 快讯（fastColumn=102 为全部频道）
        let url = "https://np-listapi.eastmoney.com/comm/web/getFastNewsList?client=web&biz=web_724&fastColumn=102&sortEnd=&pageSize=\(count)&req_trace=finance_app"
        let json = try await HTTPClient.getJSON(url)
        guard let list = json.dict("data")?.dictArray("fastNewsList") else {
            throw DataSourceError.badResponse("快讯列表为空")
        }
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        return list.compactMap { d in
            guard let title = d.string("title") ?? d.string("summary") else { return nil }
            // 快讯无 url 字段，按 code 拼正文页
            let link = d.string("code").map { "https://finance.eastmoney.com/a/\($0).html" }
            return NewsItem(
                id: d.string("code") ?? title,
                title: title,
                summary: d.string("summary") == title ? nil : d.string("summary"),
                source: "东方财富快讯",
                publishedAt: d.string("showTime").flatMap { formatter.date(from: $0) },
                url: link.flatMap { URL(string: $0) })
        }
    }

    // MARK: - 私有工具

    static func parseListQuote(_ d: [String: Any]) -> Quote? {
        guard var code = d.string("f12"), let name = d.string("f14") else { return nil }
        let market: Market
        switch d.int("f13") {
        case 0: market = .sz
        case 1: market = .sh
        case 116, 128: market = .hk
        case 105, 106, 107: market = .us
        case 100, 124:
            // 全球/港股指数市场：把东财代码归一回内部规范标识（DJIA→DJI 等），
            // 否则与请求方的 SecurityID.id 对不上而被丢弃
            if let mapped = SecurityID.emIndexCodeMap[code.uppercased()] {
                market = mapped.market
                code = mapped.code
            } else {
                market = .hk
            }
        default: market = .sz
        }
        var quote = Quote(security: SecurityID(market: market, code: code), name: name)
        quote.lastPrice = d.double("f2")
        quote.prevClose = d.double("f18")
        quote.open = d.double("f17")
        quote.high = d.double("f15")
        quote.low = d.double("f16")
        // f5 单位：A股为手（→股 ×100）；港美股本身即股（实测 f6/f5≈现价）
        quote.volume = d.double("f5").map { $0 * sharesPerVolumeUnit(market) }
        quote.amount = d.double("f6")
        quote.amplitude = d.double("f7")
        quote.turnoverRate = d.double("f8")
        quote.peRatio = d.double("f9")
        quote.volumeRatio = d.double("f10")
        quote.totalMarketCap = d.double("f20")
        quote.floatMarketCap = d.double("f21")
        quote.pbRatio = d.double("f23")
        quote.observation = observation(for: market)
        return quote
    }

    private static func observation(for market: Market, receivedAt: Date = Date()) -> SourceObservation {
        SourceObservation.make(
            source: .eastmoney,
            observedAt: nil,
            receivedAt: receivedAt,
            delay: .delayed(minutes: nil),
            market: market
        )
    }

    static func exchangeTimeZone(for market: Market) -> TimeZone {
        switch market {
        case .sh, .sz: return TimeZone(identifier: "Asia/Shanghai")!
        case .hk: return TimeZone(identifier: "Asia/Hong_Kong")!
        case .us: return TimeZone(identifier: "America/New_York")!
        }
    }
}

// MARK: - Ticket 08 Capital Fundamentals (parsers + capability + math)

enum MarketExtendedCapability: String, CaseIterable {
    case stockFundFlow, fundFlowRanking, dragonTiger, deepF10, companyProfile, convertibleBonds, ahComparison
    func isAvailable(on market: Market) -> Bool {
        switch self {
        case .stockFundFlow, .fundFlowRanking, .dragonTiger, .deepF10, .companyProfile:
            return market == .sh || market == .sz
        case .convertibleBonds, .ahComparison: return true
        }
    }
    var unavailableReasonKey: String {
        switch self {
        case .stockFundFlow: return "当前市场暂无可靠公开个股资金流；仅 A 股提供主力及分级净流入。"
        case .fundFlowRanking: return "资金流排行仅覆盖沪深 A 股公开字段。"
        case .dragonTiger: return "龙虎榜仅覆盖沪深 A 股公开披露列表，不含营业部明细。"
        case .deepF10: return "深度 F10（历史财务、十大流通股东、分红送配）目前仅可靠覆盖 A 股。"
        case .companyProfile: return "港股与美股完整公司概况字段缺少稳定公开源；仅显示可得基础资料。"
        case .convertibleBonds, .ahComparison: return "当前数据源不支持该能力。"
        }
    }
}

enum ConvertibleBondMath {
    static func convertValue(stockPrice: Double?, convertPrice: Double?) -> Double? {
        guard let stockPrice, let convertPrice, stockPrice.isFinite, convertPrice.isFinite, convertPrice > 0, stockPrice >= 0 else { return nil }
        return stockPrice / convertPrice * 100
    }
    static func premiumRate(bondPrice: Double?, convertValue: Double?) -> Double? {
        guard let bondPrice, let convertValue, bondPrice.isFinite, convertValue.isFinite, convertValue > 0, bondPrice >= 0 else { return nil }
        return (bondPrice / convertValue - 1) * 100
    }
    static func resolvedPremiumRate(bondPrice: Double?, stockPrice: Double?, convertPrice: Double?, providerPremium: Double?) -> Double? {
        if let providerPremium, providerPremium.isFinite { return providerPremium }
        return premiumRate(bondPrice: bondPrice, convertValue: convertValue(stockPrice: stockPrice, convertPrice: convertPrice))
    }
}

enum FinancialPeriodClassifier {
    static func kind(from reportDateName: String?) -> FinancialPeriodKind {
        guard let raw = reportDateName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return .other }
        if raw.contains("年报") || raw.hasSuffix("年度") { return .annual }
        if raw.contains("季报") || raw.contains("中报") || raw.contains("半年") { return .quarterly }
        return .other
    }
}

enum DividendPlanParser {
    static func basisDescription(from plan: String?) -> String? {
        guard let plan, !plan.isEmpty else { return nil }
        if plan.contains("每10股") || plan.contains("每十股") { return "每十股" }
        if plan.contains("每股") { return "每股" }
        return nil
    }
}

enum EastmoneyCapitalParser {
    static func parseFundFlow(klines: [String], receivedAt: Date = Date()) throws -> FundFlowToday {
        guard !klines.isEmpty else { throw DataSourceError.badResponse("fflow 无数据") }
        var flow = FundFlowToday()
        for line in klines {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 6, let main = Double(parts[1]), main.isFinite else { continue }
            let time = parts[0].count > 5 ? String(parts[0].suffix(5)) : parts[0]
            flow.mainTrend.append((time: time, value: main))
        }
        guard let last = klines.last?.split(separator: ",", omittingEmptySubsequences: false).map(String.init), last.count >= 6 else {
            throw DataSourceError.badResponse("fflow 尾行不完整")
        }
        flow.mainNet = Double(last[1]).flatMap { $0.isFinite ? $0 : nil }
        flow.smallNet = Double(last[2]).flatMap { $0.isFinite ? $0 : nil }
        flow.mediumNet = Double(last[3]).flatMap { $0.isFinite ? $0 : nil }
        flow.largeNet = Double(last[4]).flatMap { $0.isFinite ? $0 : nil }
        flow.ultraLargeNet = Double(last[5]).flatMap { $0.isFinite ? $0 : nil }
        flow.unit = "元"
        flow.source = .eastmoney
        flow.observedAt = observedAt(fromTrendTime: last[0], receivedAt: receivedAt)
        flow.receivedAt = receivedAt
        return flow
    }
    static func parseFundFlowRanking(diff: [[String: Any]]) -> [FundFlowRankItem] {
        diff.compactMap { d in
            guard let code = d.string("f12"), let name = d.string("f14") else { return nil }
            let market: Market = d.int("f13") == 1 ? .sh : .sz
            var item = FundFlowRankItem(security: SecurityID(market: market, code: code), name: name)
            item.lastPrice = d.double("f2"); item.changePercent = d.double("f3")
            item.mainNet = d.double("f62"); item.mainNetRatio = d.double("f184")
            return item
        }
    }
    static func parseDragonTiger(rows: [[String: Any]]) -> [DragonTigerItem] {
        rows.compactMap { d in
            guard let code = d.string("SECURITY_CODE"), let name = d.string("SECURITY_NAME_ABBR") else { return nil }
            var item = DragonTigerItem(security: SecurityID(market: code.hasPrefix("6") ? .sh : .sz, code: code), name: name)
            item.tradeDate = d.string("TRADE_DATE").map { String($0.prefix(10)) }
            item.reason = d.string("EXPLANATION")
            item.closePrice = d.double("CLOSE_PRICE"); item.changePercent = d.double("CHANGE_RATE")
            item.netBuyAmount = d.double("BILLBOARD_NET_AMT"); item.buyAmount = d.double("BILLBOARD_BUY_AMT")
            item.sellAmount = d.double("BILLBOARD_SELL_AMT"); item.turnoverRate = d.double("TURNOVERRATE")
            item.includesBrokerDetails = false
            return item
        }
    }
    static func parseProfile(_ d: [String: Any]) -> StockProfile {
        var p = StockProfile()
        p.name = d.string("f58"); p.industry = d.string("f127")
        if let raw = d.int("f189"), raw > 19_000_000 {
            let s = String(raw); p.listingDate = "\(s.prefix(4))-\(s.dropFirst(4).prefix(2))-\(s.suffix(2))"
        }
        p.totalShares = d.double("f84"); p.floatShares = d.double("f85")
        p.totalMarketCap = d.double("f116"); p.floatMarketCap = d.double("f117")
        p.eps = d.double("f55"); p.bvps = d.double("f92"); p.roe = d.double("f173")
        p.revenue = d.double("f183"); p.revenueYoY = d.double("f184")
        p.netProfit = d.double("f105"); p.netProfitYoY = d.double("f185")
        p.source = .eastmoney
        return p
    }
    static func parseHolders(rows: [[String: Any]]) -> [HolderItem] {
        rows.enumerated().map { i, d in
            HolderItem(rank: d.int("HOLDER_RANK") ?? i + 1, name: d.string("HOLDER_NAME") ?? "--",
                       shares: d.double("HOLD_NUM"), ratio: d.double("FREE_HOLDNUM_RATIO"),
                       change: d.string("HOLDNUM_CHANGE_NAME") ?? d.string("HOLD_NUM_CHANGE"),
                       endDate: d.string("END_DATE").map { String($0.prefix(10)) })
        }
    }
    static func parseDividends(rows: [[String: Any]]) -> [DividendItem] {
        rows.map { d in
            let plan = d.string("IMPL_PLAN_PROFILE") ?? d.string("ASSIGN_PROGRESS")
            return DividendItem(plan: plan,
                                exDate: d.string("EX_DIVIDEND_DATE").map { String($0.prefix(10)) },
                                recordDate: d.string("EQUITY_RECORD_DATE").map { String($0.prefix(10)) },
                                reportDate: d.string("REPORT_DATE").map { String($0.prefix(10)) },
                                status: d.string("ASSIGN_PROGRESS") ?? d.string("IMPLEMENT_PROGRESS"),
                                basis: DividendPlanParser.basisDescription(from: plan))
        }
    }
    static func parseFinancialHistory(rows: [[String: Any]]) -> [FinancialPeriodItem] {
        rows.map { d in
            var item = FinancialPeriodItem()
            let name = d.string("REPORT_DATE_NAME")
            item.reportDate = name ?? d.string("REPORT_DATE").map { String($0.prefix(10)) }
            item.periodKind = FinancialPeriodClassifier.kind(from: name)
            item.eps = d.double("EPSJB"); item.bvps = d.double("BPS"); item.roe = d.double("ROEJQ")
            item.revenue = d.double("TOTALOPERATEREVE") ?? d.double("TOTAL_OPERATE_INCOME")
            item.revenueYoY = d.double("TOTALOPERATEREVETZ")
            item.netProfit = d.double("PARENTNETPROFIT"); item.netProfitYoY = d.double("PARENTNETPROFITTZ")
            item.grossMargin = d.double("XSMLL"); item.debtRatio = d.double("ZCFZL")
            return item
        }
    }
    static func parseConvertibleBonds(rows: [[String: Any]]) -> [ConvertibleBond] {
        rows.compactMap { d in
            guard let code = d.string("SECURITY_CODE"), let name = d.string("SECURITY_NAME_ABBR") else { return nil }
            var bond = ConvertibleBond(security: SecurityID(market: code.hasPrefix("11") ? .sh : .sz, code: code), name: name)
            bond.stockCode = d.string("CONVERT_STOCK_CODE"); bond.stockName = d.string("SECURITY_SHORT_NAME")
            bond.convertPrice = d.double("TRANSFER_PRICE") ?? d.double("INITIAL_TRANSFER_PRICE")
            bond.listingDate = d.string("LISTING_DATE").map { String($0.prefix(10)) }
            bond.lastPrice = d.double("CURRENT_BOND_PRICE"); bond.changePercent = d.double("BOND_CHANGE_RATE")
            bond.stockPrice = d.double("CONVERT_STOCK_PRICE")
            bond.convertValue = d.double("TRANSFER_VALUE") ?? ConvertibleBondMath.convertValue(stockPrice: bond.stockPrice, convertPrice: bond.convertPrice)
            bond.premiumRate = ConvertibleBondMath.resolvedPremiumRate(bondPrice: bond.lastPrice, stockPrice: bond.stockPrice, convertPrice: bond.convertPrice, providerPremium: d.double("TRANSFER_PREMIUM_RATIO"))
            return bond
        }
    }
    static func parseAHComparison(diff: [[String: Any]]) -> [AHPair] {
        diff.compactMap { d in
            guard let hCode = d.string("f12"), let name = d.string("f14") else { return nil }
            var pair = AHPair(name: d.string("f193") ?? name)
            pair.hSecurity = SecurityID(market: .hk, code: hCode)
            if let aCode = d.string("f191") {
                pair.aSecurity = SecurityID(market: d.int("f192") == 1 ? .sh : .sz, code: aCode)
            }
            pair.hPrice = d.double("f2"); pair.hChangePercent = d.double("f3")
            pair.aPrice = d.double("f186"); pair.aChangePercent = d.double("f187")
            pair.premiumRate = d.double("f188")
            pair.aCurrency = "CNY"; pair.hCurrency = "HKD"
            pair.premiumSource = "东方财富公开 AH 溢价字段（含隐含汇率口径）"
            return pair
        }
    }
    private static func observedAt(fromTrendTime raw: String, receivedAt: Date) -> Date? {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        if raw.count >= 16 {
            return DateFormatter.serverFormat("yyyy-MM-dd HH:mm", timeZone: shanghai).date(from: String(raw.prefix(16)))
        }
        if raw.count >= 5 {
            let day = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: shanghai).string(from: receivedAt)
            return DateFormatter.serverFormat("yyyy-MM-dd HH:mm", timeZone: shanghai).date(from: "\(day) \(String(raw.suffix(5)))")
        }
        return nil
    }
}
