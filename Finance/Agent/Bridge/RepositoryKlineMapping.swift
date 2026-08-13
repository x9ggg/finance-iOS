import Foundation

/// Repository daily bars are oldest-first (chart convention). The engine is newest-first.
/// This flip is a storage-order conversion, not a timestamp sort.
struct MappedRepositoryKlines: Equatable, Sendable {
    var bars: [KlineBar]
    var rawHighBelowLow: Bool
    var rawNonFiniteOHLC: Bool
    var hasFormingHead: Bool
}

enum RepositoryKlineMapping {
    static let period: KLinePeriod = .day
    /// Eligible snapshot window. Fetch asks for one extra bar so a forming head can be dropped.
    static let requiredClosedBarCount = 120
    static let fetchBarCount = requiredClosedBarCount + 1
    static let timeframe = "1d"

    static func exchangeOrVenue(for market: Market) -> String {
        switch market {
        case .sh: return "SSE"
        case .sz: return "SZSE"
        case .hk: return "HKEX"
        case .us: return "NYSE"
        }
    }

    static func sessionRules(for market: Market) -> MarketSessionRules {
        MarketSessionDefaults.sessionRules(forExchange: exchangeOrVenue(for: market))
    }

    static func priceAdjustmentPolicy(for adjust: KLineAdjust) -> PriceAdjustmentPolicy {
        switch adjust {
        case .qfq: return .forwardAdjusted
        case .none, .hfq: return .rawAsTraded
        }
    }

    /// Empty matrix must fail closed — never invent a `.none` label the source cannot serve.
    static func selectAdjustment(market: Market, mode: DataSourceKind) -> KLineAdjust? {
        let supported = ChartCapabilityMatrix.supportedAdjustments(
            period: period,
            market: market,
            mode: mode
        )
        if supported.contains(.qfq) { return .qfq }
        return supported.first
    }

    static func makeSeries(
        security: SecurityID,
        providerID: String,
        adjustment: KLineAdjust
    ) -> MarketSeries {
        makeMarketSeries(
            providerID: providerID,
            exchangeOrVenue: exchangeOrVenue(for: security.market),
            sourceSymbol: security.code,
            timeframe: timeframe,
            priceAdjustmentPolicy: priceAdjustmentPolicy(for: adjustment)
        )
    }

    /// Field map only. Does not sort or drop duplicates; Core must still see those defects.
    static func mapBars(_ bars: [KLineBar], market: Market, now: Date) -> MappedRepositoryKlines {
        var engineBars: [KlineBar] = bars.reversed().map { bar in
            KlineBar(
                seq: 0,
                tsOpen: bar.date.timeIntervalSince1970 * 1_000,
                open: bar.open,
                high: bar.high,
                low: bar.low,
                close: bar.close,
                volume: bar.volume,
                amount: bar.amount ?? 0,
                pctChg: nil,
                closed: true
            )
        }

        var hasFormingHead = false
        if var head = engineBars.first,
           let newestDate = bars.last?.date,
           isFormingDailyHead(headDate: newestDate, market: market, now: now) {
            hasFormingHead = true
            head.closed = false
            engineBars[0] = head
        }

        var closedSeq = 0
        for index in engineBars.indices {
            if hasFormingHead && index == 0 {
                engineBars[index].seq = 0
                engineBars[index].closed = false
            } else {
                closedSeq += 1
                engineBars[index].seq = closedSeq
                engineBars[index].closed = true
            }
            engineBars[index] = engineBars[index].normalized()
        }

        let windowDefects = sourceDefects(in: repositoryBarsMatchingGateInput(bars, hasFormingHead: hasFormingHead))
        return MappedRepositoryKlines(
            bars: engineBars,
            rawHighBelowLow: windowDefects.rawHighBelowLow,
            rawNonFiniteOHLC: windowDefects.rawNonFiniteOHLC,
            hasFormingHead: hasFormingHead
        )
    }

    static func gateBarCount(hasFormingHead: Bool) -> Int {
        hasFormingHead ? requiredClosedBarCount + 1 : requiredClosedBarCount
    }

    /// Core walks the whole closed series before prefixing. Slice by position so the extra fetch bar stays outside the gate.
    static func gateInput(from mapping: MappedRepositoryKlines) -> [KlineBar] {
        Array(mapping.bars.prefix(gateBarCount(hasFormingHead: mapping.hasFormingHead)))
    }

    /// Oldest-first repository positions that correspond to `gateInput` after the newest-first flip.
    static func repositoryBarsMatchingGateInput(_ bars: [KLineBar], hasFormingHead: Bool) -> [KLineBar] {
        Array(bars.suffix(gateBarCount(hasFormingHead: hasFormingHead)))
    }

    static func sourceDefects(in bars: [KLineBar]) -> (rawHighBelowLow: Bool, rawNonFiniteOHLC: Bool) {
        var rawHighBelowLow = false
        var rawNonFiniteOHLC = false
        for bar in bars {
            let values = [bar.open, bar.high, bar.low, bar.close]
            if values.contains(where: { !$0.isFinite }) {
                rawNonFiniteOHLC = true
            }
            if bar.high.isFinite, bar.low.isFinite, bar.high < bar.low {
                rawHighBelowLow = true
            }
        }
        return (rawHighBelowLow, rawNonFiniteOHLC)
    }

    /// Daily repo timestamps are exchange midnights. Core `isBarStillForming("1d")` uses +24h, not session close.
    static func isFormingDailyHead(headDate: Date, market: Market, now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = market.exchangeTimeZone
        guard calendar.isDate(headDate, inSameDayAs: now) else { return false }
        return MarketClock.status(for: market, at: now) != .closed
    }
}
