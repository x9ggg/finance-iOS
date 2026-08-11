import Foundation

// MARK: - Chart selection

/// Clamps a live crosshair index when series length changes mid-gesture.
enum ChartSelection {
    static func clamped(_ index: Int?, count: Int) -> Int? {
        guard let index, count > 0 else { return nil }
        return min(max(index, 0), count - 1)
    }
}

// MARK: - Chart capability matrix

/// Documents which public sources can truthfully serve a chart period / adjustment.
/// UI only offers choices that match source capability so labels never lie.
enum ChartCapabilityMatrix {
    /// Day counts for intraday charts: 1 = one-day minute, 5 = five-day.
    static func supportsMinuteDays(
        _ days: Int,
        market: Market,
        mode: DataSourceKind
    ) -> Bool {
        guard days == 1 || days == 5 else { return false }
        if days == 1 { return true }
        switch mode {
        case .automatic:
            // US five-day falls back to Yahoo; A/H use Tencent day/query.
            return true
        case .yahoo, .eastmoney:
            return true
        case .tencent:
            return market != .us
        }
    }

    static func supportsKLine(
        period: KLinePeriod,
        market: Market,
        mode: DataSourceKind
    ) -> Bool {
        switch mode {
        case .automatic:
            // Automatic order can reach Eastmoney for A-share 120m and Yahoo for US minutes.
            if period == .min120 {
                return market == .sh || market == .sz || market == .hk
            }
            if period.isIntraday {
                // Tencent minute K is A-only; Yahoo covers HK/US minutes; Eastmoney covers A/H.
                return true
            }
            return true
        case .tencent:
            if period == .min120 { return false }
            if period.isIntraday { return market == .sh || market == .sz }
            return true
        case .yahoo:
            return period != .min120
        case .eastmoney:
            return true
        }
    }

    static func supportedAdjustments(
        period: KLinePeriod,
        market: Market,
        mode: DataSourceKind
    ) -> [KLineAdjust] {
        guard !period.isIntraday else { return [.none] }
        switch mode {
        case .yahoo:
            // Yahoo supplies adjclose for forward adjust only; no backward series.
            return [.qfq, .none]
        case .automatic:
            // Automatic US routing prefers Yahoo first; do not offer hfq labels it cannot serve.
            if market == .us { return [.qfq, .none] }
            return KLineAdjust.allCases
        case .tencent, .eastmoney:
            return KLineAdjust.allCases
        }
    }

    static func isAdjustmentSupported(
        _ adjust: KLineAdjust,
        period: KLinePeriod,
        market: Market,
        mode: DataSourceKind
    ) -> Bool {
        supportedAdjustments(period: period, market: market, mode: mode).contains(adjust)
    }
}

// MARK: - Minute layout (shared by Canvas view and unit tests)

/// Slot-based horizontal layout for one-day and multi-day minute charts.
/// Days occupy equal width; within a day, points map by sampling step so sparse
/// five-minute Yahoo series still span the full day band.
struct MinuteChartLayout: Equatable {
    struct DayBand: Equatable {
        let label: String
        let startIndex: Int
    }

    let days: [DayBand]
    let slots: [Int]
    let totalSlots: Int
    let samplingStepMinutes: Double

    static func compute(points: [MinutePoint], market: Market) -> MinuteChartLayout {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = market.exchangeTimeZone
        let formatter = DateFormatter.serverFormat("MM-dd", timeZone: calendar.timeZone)

        var days: [DayBand] = []
        var currentDay: Int?
        for (index, point) in points.enumerated() {
            let day = calendar.ordinality(of: .day, in: .era, for: point.time) ?? 0
            if day != currentDay {
                currentDay = day
                days.append(DayBand(label: formatter.string(from: point.time), startIndex: index))
            }
        }

        var step = 1.0
        if points.count > 2 {
            var diffs: [Double] = []
            for index in 1..<min(points.count, 80) {
                let diff = points[index].time.timeIntervalSince(points[index - 1].time) / 60
                if diff > 0, diff <= 30 { diffs.append(diff) }
            }
            if !diffs.isEmpty { step = diffs.sorted()[diffs.count / 2] }
        }

        let dayCount = max(days.count, 1)
        var maxPointsPerDay = max(points.count, 1)
        if days.count > 1 {
            maxPointsPerDay = 0
            for (dayIndex, day) in days.enumerated() {
                let end = dayIndex + 1 < days.count ? days[dayIndex + 1].startIndex : points.count
                maxPointsPerDay = max(maxPointsPerDay, end - day.startIndex)
            }
        }
        let expectedPerDay = max(Int((Double(market.minutesPerDay) / step).rounded()), maxPointsPerDay, 2)
        var slots = [Int](repeating: 0, count: points.count)
        for (dayIndex, day) in days.enumerated() {
            let end = dayIndex + 1 < days.count ? days[dayIndex + 1].startIndex : points.count
            for pointIndex in day.startIndex..<end {
                slots[pointIndex] = dayIndex * expectedPerDay + min(pointIndex - day.startIndex, expectedPerDay - 1)
            }
        }
        return MinuteChartLayout(
            days: days,
            slots: slots,
            totalSlots: expectedPerDay * dayCount,
            samplingStepMinutes: step
        )
    }

    /// Gesture X → nearest data index via monotonic slot table.
    func nearestIndex(atX x: CGFloat, width: CGFloat) -> Int? {
        guard !slots.isEmpty, totalSlots > 1, width > 0 else {
            return slots.isEmpty ? nil : 0
        }
        let targetSlot = Double(x / width) * Double(totalSlots - 1)
        var low = 0
        var high = slots.count - 1
        while low < high {
            let mid = (low + high) / 2
            if Double(slots[mid]) < targetSlot { low = mid + 1 } else { high = mid }
        }
        if low > 0,
           abs(Double(slots[low - 1]) - targetSlot) <= abs(Double(slots[low]) - targetSlot) {
            return low - 1
        }
        return low
    }
}

// MARK: - Inspection summaries (legend + VoiceOver)

struct MinuteInspection: Equatable {
    let time: Date
    let price: Double
    let changePercent: Double?
    let avgPrice: Double?
    let volume: Double
    let market: Market

    static func make(chart: MinuteChart, index: Int) -> MinuteInspection? {
        guard chart.points.indices.contains(index) else { return nil }
        let point = chart.points[index]
        let change: Double? = chart.prevClose > 0
            ? (point.price - chart.prevClose) / chart.prevClose * 100
            : nil
        return MinuteInspection(
            time: point.time,
            price: point.price,
            changePercent: change,
            avgPrice: point.avgPrice.flatMap { $0 > 0 ? $0 : nil },
            volume: point.volume,
            market: chart.market
        )
    }

    var accessibilitySummary: String {
        var parts: [String] = []
        let formatter = DateFormatter.serverFormat(
            "HH:mm",
            timeZone: market.exchangeTimeZone
        )
        parts.append(formatter.string(from: time))
        parts.append(Format.price(price, market: market))
        if let changePercent {
            parts.append(Format.percent(changePercent))
        }
        if let avgPrice {
            parts.append("均 \(Format.price(avgPrice, market: market))")
        }
        parts.append("量 \(Format.volumeInLots(volume, market: market))")
        return parts.joined(separator: ", ")
    }
}

struct KLineInspection: Equatable {
    let date: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let changePercent: Double?
    let volume: Double
    let market: Market

    static func make(bars: [KLineBar], index: Int, market: Market) -> KLineInspection? {
        guard bars.indices.contains(index) else { return nil }
        let bar = bars[index]
        let reference = index > 0 ? bars[index - 1].close : bar.open
        let change: Double? = reference > 0
            ? (bar.close - reference) / reference * 100
            : nil
        return KLineInspection(
            date: bar.date,
            open: bar.open,
            high: bar.high,
            low: bar.low,
            close: bar.close,
            changePercent: change,
            volume: bar.volume,
            market: market
        )
    }

    var accessibilitySummary: String {
        let formatter = DateFormatter.serverFormat("yy/MM/dd", timeZone: market.exchangeTimeZone)
        var parts = [
            formatter.string(from: date),
            "开 \(Format.price(open, market: market))",
            "高 \(Format.price(high, market: market))",
            "低 \(Format.price(low, market: market))",
            "收 \(Format.price(close, market: market))",
        ]
        if let changePercent {
            parts.append(Format.percent(changePercent))
        }
        parts.append("量 \(Format.volumeInLots(volume, market: market))")
        return parts.joined(separator: ", ")
    }
}

// MARK: - Series sanitization

enum ChartSeriesSanitizer {
    /// Drops non-finite or non-positive prices used as zero placeholders that would explode axes.
    static func sanitizeMinutePoints(_ points: [MinutePoint]) -> [MinutePoint] {
        points.compactMap { point in
            guard point.price.isFinite, point.price > 0,
                  point.volume.isFinite, point.volume >= 0 else { return nil }
            let avg = point.avgPrice.flatMap { value -> Double? in
                guard value.isFinite, value > 0 else { return nil }
                return value
            }
            return MinutePoint(time: point.time, price: point.price, avgPrice: avg, volume: point.volume)
        }
    }

    static func sanitizeBars(_ bars: [KLineBar]) -> [KLineBar] {
        bars.filter { bar in
            bar.open.isFinite && bar.high.isFinite && bar.low.isFinite && bar.close.isFinite
                && bar.volume.isFinite && bar.volume >= 0
                && bar.low >= 0 && bar.high >= bar.low
                && bar.high >= max(bar.open, bar.close)
                && bar.low <= min(bar.open, bar.close)
        }
    }
}
