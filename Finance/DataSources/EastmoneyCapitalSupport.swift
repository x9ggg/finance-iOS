import Foundation

enum MarketExtendedCapability: String, CaseIterable {
    case stockFundFlow, fundFlowRanking, dragonTiger, deepF10, companyProfile, convertibleBonds, ahComparison

    func isAvailable(on market: Market) -> Bool {
        switch self {
        case .stockFundFlow, .fundFlowRanking, .dragonTiger, .deepF10, .companyProfile:
            return market == .sh || market == .sz
        case .convertibleBonds, .ahComparison:
            return true
        }
    }

    var unavailableReasonKey: String {
        switch self {
        case .stockFundFlow:
            return "当前市场暂无可靠公开个股资金流；仅 A 股提供主力及分级净流入。"
        case .fundFlowRanking:
            return "资金流排行仅覆盖沪深 A 股公开字段。"
        case .dragonTiger:
            return "龙虎榜仅覆盖沪深 A 股公开披露列表，不含营业部明细。"
        case .deepF10:
            return "深度 F10（历史财务、十大流通股东、分红送配）目前仅可靠覆盖 A 股。"
        case .companyProfile:
            return "港股与美股完整公司概况字段缺少稳定公开源；仅显示可得基础资料。"
        case .convertibleBonds, .ahComparison:
            return "当前数据源不支持该能力。"
        }
    }
}

enum ConvertibleBondMath {
    static func convertValue(stockPrice: Double?, convertPrice: Double?) -> Double? {
        guard let stockPrice, let convertPrice, stockPrice.isFinite, convertPrice.isFinite, convertPrice > 0, stockPrice >= 0 else {
            return nil
        }
        return stockPrice / convertPrice * 100
    }

    static func premiumRate(bondPrice: Double?, convertValue: Double?) -> Double? {
        guard let bondPrice, let convertValue, bondPrice.isFinite, convertValue.isFinite, convertValue > 0, bondPrice >= 0 else {
            return nil
        }
        return (bondPrice / convertValue - 1) * 100
    }

    static func resolvedPremiumRate(
        bondPrice: Double?,
        stockPrice: Double?,
        convertPrice: Double?,
        providerPremium: Double?
    ) -> Double? {
        if let providerPremium, providerPremium.isFinite {
            return providerPremium
        }
        return premiumRate(
            bondPrice: bondPrice,
            convertValue: convertValue(stockPrice: stockPrice, convertPrice: convertPrice)
        )
    }
}

enum FinancialPeriodClassifier {
    static func kind(from reportDateName: String?) -> FinancialPeriodKind {
        guard let raw = reportDateName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .other
        }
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
            item.lastPrice = d.double("f2")
            item.changePercent = d.double("f3")
            item.mainNet = d.double("f62")
            item.mainNetRatio = d.double("f184")
            return item
        }
    }

    static func parseDragonTiger(rows: [[String: Any]]) -> [DragonTigerItem] {
        rows.compactMap { d in
            guard let code = d.string("SECURITY_CODE"), let name = d.string("SECURITY_NAME_ABBR") else { return nil }
            var item = DragonTigerItem(security: SecurityID(market: code.hasPrefix("6") ? .sh : .sz, code: code), name: name)
            item.tradeDate = d.string("TRADE_DATE").map { String($0.prefix(10)) }
            item.reason = d.string("EXPLANATION")
            item.closePrice = d.double("CLOSE_PRICE")
            item.changePercent = d.double("CHANGE_RATE")
            item.netBuyAmount = d.double("BILLBOARD_NET_AMT")
            item.buyAmount = d.double("BILLBOARD_BUY_AMT")
            item.sellAmount = d.double("BILLBOARD_SELL_AMT")
            item.turnoverRate = d.double("TURNOVERRATE")
            item.includesBrokerDetails = false
            return item
        }
    }

    static func parseProfile(_ d: [String: Any]) -> StockProfile {
        var p = StockProfile()
        p.name = d.string("f58")
        p.industry = d.string("f127")
        if let raw = d.int("f189"), raw > 19_000_000 {
            let s = String(raw)
            p.listingDate = "\(s.prefix(4))-\(s.dropFirst(4).prefix(2))-\(s.suffix(2))"
        }
        p.totalShares = d.double("f84")
        p.floatShares = d.double("f85")
        p.totalMarketCap = d.double("f116")
        p.floatMarketCap = d.double("f117")
        p.eps = d.double("f55")
        p.bvps = d.double("f92")
        p.roe = d.double("f173")
        p.revenue = d.double("f183")
        p.revenueYoY = d.double("f184")
        p.netProfit = d.double("f105")
        p.netProfitYoY = d.double("f185")
        p.source = .eastmoney
        return p
    }

    static func parseHolders(rows: [[String: Any]]) -> [HolderItem] {
        rows.enumerated().map { i, d in
            HolderItem(
                rank: d.int("HOLDER_RANK") ?? i + 1,
                name: d.string("HOLDER_NAME") ?? "--",
                shares: d.double("HOLD_NUM"),
                ratio: d.double("FREE_HOLDNUM_RATIO"),
                change: d.string("HOLDNUM_CHANGE_NAME") ?? d.string("HOLD_NUM_CHANGE"),
                endDate: d.string("END_DATE").map { String($0.prefix(10)) }
            )
        }
    }

    static func parseDividends(rows: [[String: Any]]) -> [DividendItem] {
        rows.map { d in
            let plan = d.string("IMPL_PLAN_PROFILE") ?? d.string("ASSIGN_PROGRESS")
            return DividendItem(
                plan: plan,
                exDate: d.string("EX_DIVIDEND_DATE").map { String($0.prefix(10)) },
                recordDate: d.string("EQUITY_RECORD_DATE").map { String($0.prefix(10)) },
                reportDate: d.string("REPORT_DATE").map { String($0.prefix(10)) },
                status: d.string("ASSIGN_PROGRESS") ?? d.string("IMPLEMENT_PROGRESS"),
                basis: DividendPlanParser.basisDescription(from: plan)
            )
        }
    }

    static func parseFinancialHistory(rows: [[String: Any]]) -> [FinancialPeriodItem] {
        rows.map { d in
            var item = FinancialPeriodItem()
            let name = d.string("REPORT_DATE_NAME")
            item.reportDate = name ?? d.string("REPORT_DATE").map { String($0.prefix(10)) }
            item.periodKind = FinancialPeriodClassifier.kind(from: name)
            item.eps = d.double("EPSJB")
            item.bvps = d.double("BPS")
            item.roe = d.double("ROEJQ")
            item.revenue = d.double("TOTALOPERATEREVE") ?? d.double("TOTAL_OPERATE_INCOME")
            item.revenueYoY = d.double("TOTALOPERATEREVETZ")
            item.netProfit = d.double("PARENTNETPROFIT")
            item.netProfitYoY = d.double("PARENTNETPROFITTZ")
            item.grossMargin = d.double("XSMLL")
            item.debtRatio = d.double("ZCFZL")
            return item
        }
    }

    static func parseConvertibleBonds(rows: [[String: Any]]) -> [ConvertibleBond] {
        rows.compactMap { d in
            guard let code = d.string("SECURITY_CODE"), let name = d.string("SECURITY_NAME_ABBR") else { return nil }
            var bond = ConvertibleBond(security: SecurityID(market: code.hasPrefix("11") ? .sh : .sz, code: code), name: name)
            bond.stockCode = d.string("CONVERT_STOCK_CODE")
            bond.stockName = d.string("SECURITY_SHORT_NAME")
            bond.convertPrice = d.double("TRANSFER_PRICE") ?? d.double("INITIAL_TRANSFER_PRICE")
            bond.listingDate = d.string("LISTING_DATE").map { String($0.prefix(10)) }
            bond.lastPrice = d.double("CURRENT_BOND_PRICE")
            bond.changePercent = d.double("BOND_CHANGE_RATE")
            bond.stockPrice = d.double("CONVERT_STOCK_PRICE")
            bond.convertValue = d.double("TRANSFER_VALUE")
                ?? ConvertibleBondMath.convertValue(stockPrice: bond.stockPrice, convertPrice: bond.convertPrice)
            bond.premiumRate = ConvertibleBondMath.resolvedPremiumRate(
                bondPrice: bond.lastPrice,
                stockPrice: bond.stockPrice,
                convertPrice: bond.convertPrice,
                providerPremium: d.double("TRANSFER_PREMIUM_RATIO")
            )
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
            pair.hPrice = d.double("f2")
            pair.hChangePercent = d.double("f3")
            pair.aPrice = d.double("f186")
            pair.aChangePercent = d.double("f187")
            pair.premiumRate = d.double("f188")
            pair.aCurrency = "CNY"
            pair.hCurrency = "HKD"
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
