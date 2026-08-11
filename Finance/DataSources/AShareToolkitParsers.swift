import Foundation

/// Ticket 07 — A 股市场工具脱敏解析边界。
/// UI 与网络层不进入本文件；契约测试直接覆盖这些纯函数。
enum AShareToolkitParsers {

    // MARK: Order book

    /// 东财 stock/get 五档：量字段单位为手 → 股 ×100。档位按买一/卖一 → 五升序。
    static func parseEastmoneyOrderBook(
        _ d: [String: Any],
        market: Market,
        receivedAt: Date = Date()
    ) -> OrderBook? {
        if market == .hk || market == .us { return nil }
        let askPairs: [(String, String)] = [
            ("f39", "f40"), ("f37", "f38"), ("f35", "f36"), ("f33", "f34"), ("f31", "f32"),
        ]
        let bidPairs: [(String, String)] = [
            ("f19", "f20"), ("f17", "f18"), ("f15", "f16"), ("f13", "f14"), ("f11", "f12"),
        ]
        var book = OrderBook()
        let lotScale: Double = (market == .sh || market == .sz) ? 100 : 1
        for (p, v) in askPairs {
            if let price = d.double(p), let vol = d.double(v), price > 0, vol > 0 {
                book.asks.append(OrderBook.Level(price: price, volume: vol * lotScale))
            }
        }
        for (p, v) in bidPairs {
            if let price = d.double(p), let vol = d.double(v), price > 0, vol > 0 {
                book.bids.append(OrderBook.Level(price: price, volume: vol * lotScale))
            }
        }
        guard !book.isEmpty else { return nil }
        book.observation = SourceObservation.make(
            source: .eastmoney,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .bestEffort,
            market: market
        )
        return book
    }

    /// 新浪 GBK 盘口字段：量已为股。
    static func parseSinaOrderBookFields(
        _ parts: [String],
        market: Market = .sh,
        receivedAt: Date = Date()
    ) -> OrderBook? {
        guard parts.count >= 30 else { return nil }
        var book = OrderBook()
        for level in 0..<5 {
            if let vol = Double(parts[10 + level * 2]), let price = Double(parts[11 + level * 2]),
               price > 0, vol > 0 {
                book.bids.append(OrderBook.Level(price: price, volume: vol))
            }
            if let vol = Double(parts[20 + level * 2]), let price = Double(parts[21 + level * 2]),
               price > 0, vol > 0 {
                book.asks.append(OrderBook.Level(price: price, volume: vol))
            }
        }
        guard !book.isEmpty else { return nil }
        book.observation = SourceObservation.make(
            source: .sina,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .bestEffort,
            market: market
        )
        return book
    }

    /// 腾讯快照五档：量字段为手 → 股 ×100；港美返回 nil。
    static func parseTencentOrderBook(
        fields: TencentSnapshotFields,
        market: Market,
        receivedAt: Date = Date()
    ) -> OrderBook? {
        if market == .hk || market == .us { return nil }
        var book = OrderBook()
        for level in 0..<5 {
            if let bid = fields.orderBookLevel(side: .bid, level: level) {
                book.bids.append(bid)
            }
            if let ask = fields.orderBookLevel(side: .ask, level: level) {
                book.asks.append(ask)
            }
        }
        guard !book.isEmpty else { return nil }
        book.observation = SourceObservation.make(
            source: .tencent,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .bestEffort,
            market: market
        )
        return book
    }

    // MARK: Ticks

    /// 东财 details 行：`时间,价格,手数,单数,方向(2买/1卖/4中性)`；最新在前。
    static func parseTickTrades(details: [String], market: Market) throws -> [TickTrade] {
        guard market == .sh || market == .sz else {
            throw DataSourceError.unsupported(capability: "逐笔成交明细", provider: "东方财富 (akshare)")
        }
        var trades: [TickTrade] = []
        for line in details {
            let parts = line.split(separator: ",").map(String.init)
            guard parts.count >= 5,
                  let price = Double(parts[1]), price.isFinite, price > 0,
                  let vol = Double(parts[2]), vol.isFinite, vol >= 0 else { continue }
            let direction: TickTrade.Direction
            switch parts[4] {
            case "2": direction = .buy
            case "1": direction = .sell
            default: direction = .neutral
            }
            trades.append(TickTrade(time: parts[0], price: price, volume: vol, direction: direction))
        }
        return trades.reversed()
    }

    // MARK: Stock pools

    static func parseStockPoolItems(
        _ pool: [[String: Any]],
        receivedAt: Date = Date()
    ) -> [LimitUpItem] {
        let observation = SourceObservation.make(
            source: .eastmoney,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .bestEffort,
            market: .sh
        )
        return pool.compactMap { d in
            guard let code = d.string("c") ?? d.int("c").map({ String(format: "%06d", $0) }),
                  let name = d.string("n"), !name.isEmpty else { return nil }
            let market: Market = (d.int("m") == 1) ? .sh : .sz
            var item = LimitUpItem(security: SecurityID(market: market, code: code), name: name)
            item.lastPrice = d.double("p").map { $0 / 1000 }
            item.changePercent = d.double("zdp")
            item.sealAmount = d.double("fund")
            if let sealTime = d.int("fbt") ?? d.int("lbt") {
                let s = String(format: "%06d", sealTime)
                item.firstSealTime = "\(s.prefix(2)):\(s.dropFirst(2).prefix(2)):\(s.suffix(2))"
            }
            item.breakCount = d.int("zbc") ?? d.int("oc")
            item.streak = d.int("lbc") ?? d.int("days")
            item.industry = d.string("hybk")
            item.observation = observation
            return item
        }
    }

    // MARK: IPO

    static func parseIPOCalendarRows(
        _ rows: [[String: Any]],
        receivedAt: Date = Date()
    ) -> [IPOItem] {
        let observation = SourceObservation.make(
            source: .eastmoney,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .unknown,
            market: .sh
        )
        return rows.compactMap { d in
            guard let name = d.string("SECURITY_NAME"), !name.isEmpty else { return nil }
            let code = d.string("APPLY_CODE") ?? d.string("SECURITY_CODE") ?? name
            return IPOItem(
                code: code,
                name: name,
                market: d.string("TRADE_MARKET"),
                issuePrice: d.double("ISSUE_PRICE"),
                peRatio: d.double("AFTER_ISSUE_PE") ?? d.double("ISSUE_PE_RATIO"),
                applyDate: d.string("APPLY_DATE").map { String($0.prefix(10)) },
                listingDate: d.string("LISTING_DATE").map { String($0.prefix(10)) },
                lotRate: d.double("ONLINE_ISSUE_LWR"),
                firstDayGain: d.double("LD_CLOSE_CHANGE"),
                observation: observation
            )
        }
    }

    // MARK: Breadth

    static func aggregateMarketBreadth(
        rows: [[String: Any]],
        receivedAt: Date = Date()
    ) -> MarketBreadth {
        var breadth = MarketBreadth()
        var counted = 0
        for d in rows {
            guard let change = d.double("f3") else { continue }
            counted += 1
            let code = d.string("f12") ?? ""
            let limitRate: Double = (code.hasPrefix("30") || code.hasPrefix("68")) ? 19.9 : 9.9
            if change > 0 { breadth.riseCount += 1 }
            else if change < 0 { breadth.fallCount += 1 }
            else { breadth.flatCount += 1 }
            if change >= limitRate { breadth.limitUpCount += 1 }
            if change <= -limitRate { breadth.limitDownCount += 1 }
            let bucket: Int
            switch change {
            case ..<(-limitRate + 0.01): bucket = 0
            case ..<(-5): bucket = 1
            case ..<(-2): bucket = 2
            case ..<0: bucket = 3
            case 0: bucket = 4
            case ..<2: bucket = 5
            case ..<5: bucket = 6
            case ..<(limitRate - 0.01): bucket = 7
            default: bucket = 8
            }
            breadth.buckets[bucket] += 1
        }
        breadth.methodologyNote =
            "口径：沪深 A 股公开列表涨跌幅本地聚合（主板±9.9%、创业/科创±19.9% 近似涨跌停）；已统计 \(counted) 只，停牌无涨跌幅不计入。"
        breadth.observation = SourceObservation.make(
            source: .eastmoney,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .bestEffort,
            market: .sh
        )
        return breadth
    }

    // MARK: Stock Connect

    static func parseHSGTSummary(
        _ d: [String: Any],
        receivedAt: Date = Date()
    ) -> HSGTSummary {
        var summary = HSGTSummary()
        let wan = 10_000.0
        if let hk2sh = d.dict("hk2sh"), let hk2sz = d.dict("hk2sz") {
            summary.date = hk2sh.string("date2") ?? hk2sh.string("date")
            summary.northTradeAmount =
                ((hk2sh.double("buySellAmt") ?? 0) + (hk2sz.double("buySellAmt") ?? 0)) * wan
        }
        summary.northNetBuy = nil
        summary.northboundNetBuyDiscontinued = true
        if let sh2hk = d.dict("sh2hk"), let sz2hk = d.dict("sz2hk") {
            summary.southNetBuy = ((sh2hk.double("netBuyAmt") ?? 0) + (sz2hk.double("netBuyAmt") ?? 0)) * wan
            summary.southBuy = ((sh2hk.double("buyAmt") ?? 0) + (sz2hk.double("buyAmt") ?? 0)) * wan
            summary.southSell = ((sh2hk.double("sellAmt") ?? 0) + (sz2hk.double("sellAmt") ?? 0)) * wan
            summary.southAccumulated =
                ((sh2hk.double("allNetAmtIn") ?? 0) + (sz2hk.double("allNetAmtIn") ?? 0)) * 1_000
        }
        summary.observation = SourceObservation.make(
            source: .eastmoney,
            observedAt: receivedAt,
            receivedAt: receivedAt,
            delay: .unknown,
            market: .sh
        )
        return summary
    }
}

// MARK: - EastmoneyProvider 兼容别名（既有测试/调用点可直接用 Provider 静态方法）

extension EastmoneyProvider {
    static func parseOrderBook(
        _ d: [String: Any],
        market: Market,
        receivedAt: Date = Date()
    ) -> OrderBook? {
        AShareToolkitParsers.parseEastmoneyOrderBook(d, market: market, receivedAt: receivedAt)
    }

    static func parseSinaOrderBookFields(
        _ parts: [String],
        market: Market = .sh,
        receivedAt: Date = Date()
    ) -> OrderBook? {
        AShareToolkitParsers.parseSinaOrderBookFields(parts, market: market, receivedAt: receivedAt)
    }

    static func parseTickTrades(details: [String], market: Market) throws -> [TickTrade] {
        try AShareToolkitParsers.parseTickTrades(details: details, market: market)
    }

    static func parseStockPoolItems(
        _ pool: [[String: Any]],
        receivedAt: Date = Date()
    ) -> [LimitUpItem] {
        AShareToolkitParsers.parseStockPoolItems(pool, receivedAt: receivedAt)
    }

    static func parseIPOCalendarRows(
        _ rows: [[String: Any]],
        receivedAt: Date = Date()
    ) -> [IPOItem] {
        AShareToolkitParsers.parseIPOCalendarRows(rows, receivedAt: receivedAt)
    }

    static func aggregateMarketBreadth(
        rows: [[String: Any]],
        receivedAt: Date = Date()
    ) -> MarketBreadth {
        AShareToolkitParsers.aggregateMarketBreadth(rows: rows, receivedAt: receivedAt)
    }

    static func parseHSGTSummary(
        _ d: [String: Any],
        receivedAt: Date = Date()
    ) -> HSGTSummary {
        AShareToolkitParsers.parseHSGTSummary(d, receivedAt: receivedAt)
    }
}
