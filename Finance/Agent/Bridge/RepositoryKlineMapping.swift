import Foundation

/// Repository daily bars are oldest-first (chart convention). The engine is newest-first.
/// This flip is a storage-order conversion, not a timestamp sort.
struct MappedRepositoryKlines: Equatable, Sendable {
    var bars: [KlineBar]
    var rawHighBelowLow: Bool
    var rawNonFiniteOHLC: Bool
    var hasFormingHead: Bool
    var sourceIssues: [DataQualityIssue]
}

enum RepositoryKlineMapping {
    private struct IndexedRepositoryBar {
        let sourceIndex: Int
        let timestamp: Double
        let bar: KLineBar
    }

    /// The repaired repository window before it crosses into the Core gate.
    /// Keeping the source diagnosis alongside the selected, sanitised bars makes
    /// recovery observable without leaking repository repair rules into `mapBars`.
    private struct CanonicalizedRepositoryBars {
        let sanitizedChronological: [KLineBar]
        let hasFormingHead: Bool
        let rawHighBelowLow: Bool
        let rawNonFiniteOHLC: Bool
        let sourceIssues: [DataQualityIssue]
    }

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

    /// Canonicalise the Repository response before the Core quality gate sees it.
    ///
    /// The Repository normally returns oldest-first, but a public source can return
    /// a recoverable permutation or duplicate timestamp. Keep one deterministic bar
    /// per timestamp: the last occurrence in the original response wins, then sort
    /// chronologically and reverse for the Core's newest-first contract. The source
    /// defects are retained separately so diagnostics do not disappear after repair.
    static func mapBars(_ bars: [KLineBar], market: Market, now: Date) -> MappedRepositoryKlines {
        let canonical = canonicalize(bars, market: market, now: now)
        var engineBars: [KlineBar] = canonical.sanitizedChronological.reversed().map { bar in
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

        if canonical.hasFormingHead, var head = engineBars.first {
            head.closed = false
            engineBars[0] = head
        }

        var closedSeq = 0
        for index in engineBars.indices {
            if canonical.hasFormingHead && index == 0 {
                engineBars[index].seq = 0
                engineBars[index].closed = false
            } else {
                closedSeq += 1
                engineBars[index].seq = closedSeq
                engineBars[index].closed = true
            }
            engineBars[index] = engineBars[index].normalized()
        }

        return MappedRepositoryKlines(
            bars: engineBars,
            rawHighBelowLow: canonical.rawHighBelowLow,
            rawNonFiniteOHLC: canonical.rawNonFiniteOHLC,
            hasFormingHead: canonical.hasFormingHead,
            sourceIssues: canonical.sourceIssues
        )
    }

    private static func canonicalize(
        _ bars: [KLineBar],
        market: Market,
        now: Date
    ) -> CanonicalizedRepositoryBars {
        let indexed = bars.enumerated().compactMap { index, bar -> IndexedRepositoryBar? in
            guard let timestamp = canonicalTimestampMilliseconds(for: bar) else { return nil }
            return IndexedRepositoryBar(sourceIndex: index, timestamp: timestamp, bar: bar)
        }
        let sorted = indexed.sorted {
            $0.timestamp == $1.timestamp
                ? $0.sourceIndex < $1.sourceIndex
                : $0.timestamp < $1.timestamp
        }

        // Last response entry wins for an identical timestamp. This is stable for
        // a fixed provider payload and avoids sending duplicate bars to the Core.
        var uniqueChronological: [IndexedRepositoryBar] = []
        uniqueChronological.reserveCapacity(sorted.count)
        for item in sorted {
            if let last = uniqueChronological.last, last.timestamp == item.timestamp {
                uniqueChronological[uniqueChronological.index(before: uniqueChronological.endIndex)] = item
            } else {
                uniqueChronological.append(item)
            }
        }

        let newestDate = uniqueChronological.last.map {
            Date(timeIntervalSince1970: $0.timestamp / 1_000)
        }
        let hasFormingHead = newestDate.map {
            isFormingDailyHead(headDate: $0, market: market, now: now)
        } ?? false
        let analysisCount = hasFormingHead ? fetchBarCount : requiredClosedBarCount
        let analysisChronological = Array(uniqueChronological.suffix(analysisCount))
        let selectedChronological = Array(uniqueChronological.suffix(fetchBarCount))
        let selectedTimestamps = Set(analysisChronological.map { Int64($0.timestamp) })
        let selectedSource = indexed.filter { selectedTimestamps.contains(Int64($0.timestamp)) }
        let sourceDefects = sourceDefects(in: selectedSource.map(\.bar))
        let sanitizedChronological = selectedChronological.compactMap { sanitize($0.bar) }

        return CanonicalizedRepositoryBars(
            sanitizedChronological: sanitizedChronological,
            hasFormingHead: hasFormingHead && sanitizedChronological.last?.date == newestDate,
            rawHighBelowLow: sourceDefects.rawHighBelowLow,
            rawNonFiniteOHLC: sourceDefects.rawNonFiniteOHLC,
            sourceIssues: timestampIssues(in: selectedSource)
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

    private static func canonicalTimestampMilliseconds(for bar: KLineBar) -> Double? {
        let seconds = bar.date.timeIntervalSince1970
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds * 1_000
    }

    private static func timestampIssues(in bars: [IndexedRepositoryBar]) -> [DataQualityIssue] {
        var issues: [DataQualityIssue] = []
        var seen = Set<Int64>()
        var previous: IndexedRepositoryBar?
        for item in bars {
            let timestamp = Int64(item.timestamp)
            if !seen.insert(timestamp).inserted,
               !issues.contains(where: { $0.code == .duplicateTimestamps }) {
                issues.append(DataQualityIssue(
                    code: .duplicateTimestamps,
                    message: "重复时间戳 \(timestamp)（UTC epoch ms），已按确定性规则保留一根"
                ))
            }
            if let previous, item.timestamp < previous.timestamp,
               !issues.contains(where: { $0.code == .outOfOrderTimestamps }) {
                issues.append(DataQualityIssue(
                    code: .outOfOrderTimestamps,
                    message: "时间戳乱序：\(Int64(previous.timestamp)) 之后出现更早的 \(timestamp)，已排序恢复"
                ))
            }
            previous = item
        }
        return issues
    }

    private static func sanitize(_ bar: KLineBar) -> KLineBar? {
        let values = [bar.open, bar.high, bar.low, bar.close].filter(\.isFinite)
        guard !values.isEmpty else { return nil }

        var high = bar.high.isFinite ? bar.high : (values.max() ?? 0)
        var low = bar.low.isFinite ? bar.low : (values.min() ?? 0)
        if high < low { swap(&high, &low) }
        guard high.isFinite, low.isFinite else { return nil }

        let fallback = bar.close.isFinite ? bar.close : (bar.open.isFinite ? bar.open : (low + high) / 2)
        let open = min(max(bar.open.isFinite ? bar.open : fallback, low), high)
        let close = min(max(bar.close.isFinite ? bar.close : open, low), high)
        guard [open, high, low, close].allSatisfy(\.isFinite) else { return nil }

        return KLineBar(
            date: bar.date,
            open: open,
            high: high,
            low: low,
            close: close,
            volume: bar.volume.isFinite ? max(0, bar.volume) : 0,
            amount: bar.amount?.isFinite == true ? max(0, bar.amount!) : 0
        )
    }

    /// Daily repo timestamps are exchange midnights. Core `isBarStillForming("1d")` uses +24h, not session close.
    static func isFormingDailyHead(headDate: Date, market: Market, now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = market.exchangeTimeZone
        guard calendar.isDate(headDate, inSameDayAs: now) else { return false }
        return MarketClock.status(for: market, at: now) != .closed
    }
}
