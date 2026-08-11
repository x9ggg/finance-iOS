import Foundation

/// K 线技术指标计算。算法采用公开标准定义并在本地计算。
/// 所有函数返回与输入等长的数组，数据不足处为 nil。
enum Indicators {

    // MARK: - MA 移动平均

    static func ma(_ bars: [KLineBar], period: Int) -> [Double?] {
        var result = [Double?](repeating: nil, count: bars.count)
        guard bars.count >= period, period > 0 else { return result }
        var sum = 0.0
        for index in 0..<bars.count {
            sum += bars[index].close
            if index >= period { sum -= bars[index - period].close }
            if index >= period - 1 { result[index] = sum / Double(period) }
        }
        return result
    }

    // MARK: - EMA 指数移动平均

    static func ema(_ values: [Double], period: Int) -> [Double] {
        guard !values.isEmpty else { return [] }
        var result = [Double](repeating: 0, count: values.count)
        let alpha = 2.0 / Double(period + 1)
        result[0] = values[0]
        for index in 1..<values.count {
            result[index] = alpha * values[index] + (1 - alpha) * result[index - 1]
        }
        return result
    }

    // MARK: - BOLL 布林线 (N=20, K=2)

    struct BOLL {
        let mid: [Double?]
        let upper: [Double?]
        let lower: [Double?]
    }

    static func boll(_ bars: [KLineBar], period: Int = 20, k: Double = 2) -> BOLL {
        let mid = ma(bars, period: period)
        var upper = [Double?](repeating: nil, count: bars.count)
        var lower = [Double?](repeating: nil, count: bars.count)
        for index in 0..<bars.count {
            guard let m = mid[index], index >= period - 1 else { continue }
            var variance = 0.0
            for j in (index - period + 1)...index {
                let diff = bars[j].close - m
                variance += diff * diff
            }
            let std = (variance / Double(period)).squareRoot()
            upper[index] = m + k * std
            lower[index] = m - k * std
        }
        return BOLL(mid: mid, upper: upper, lower: lower)
    }

    // MARK: - MACD (12, 26, 9)

    struct MACD {
        let dif: [Double]
        let dea: [Double]
        let bar: [Double]  // MACD 柱 = (DIF-DEA)×2
    }

    static func macd(_ bars: [KLineBar], short: Int = 12, long: Int = 26, signal: Int = 9) -> MACD {
        let closes = bars.map { $0.close }
        guard !closes.isEmpty else { return MACD(dif: [], dea: [], bar: []) }
        let emaShort = ema(closes, period: short)
        let emaLong = ema(closes, period: long)
        let dif = zip(emaShort, emaLong).map { $0 - $1 }
        let dea = ema(dif, period: signal)
        let bar = zip(dif, dea).map { ($0 - $1) * 2 }
        return MACD(dif: dif, dea: dea, bar: bar)
    }

    // MARK: - KDJ (9, 3, 3)

    struct KDJ {
        let k: [Double]
        let d: [Double]
        let j: [Double]
    }

    static func kdj(_ bars: [KLineBar], period: Int = 9) -> KDJ {
        guard !bars.isEmpty else { return KDJ(k: [], d: [], j: []) }
        var kValues = [Double](repeating: 50, count: bars.count)
        var dValues = [Double](repeating: 50, count: bars.count)
        var jValues = [Double](repeating: 50, count: bars.count)
        for index in 0..<bars.count {
            let start = max(0, index - period + 1)
            let window = bars[start...index]
            let highest = window.map { $0.high }.max() ?? bars[index].high
            let lowest = window.map { $0.low }.min() ?? bars[index].low
            let rsv: Double = highest > lowest
                ? (bars[index].close - lowest) / (highest - lowest) * 100
                : 50
            let prevK = index > 0 ? kValues[index - 1] : 50
            let prevD = index > 0 ? dValues[index - 1] : 50
            kValues[index] = prevK * 2 / 3 + rsv / 3
            dValues[index] = prevD * 2 / 3 + kValues[index] / 3
            jValues[index] = 3 * kValues[index] - 2 * dValues[index]
        }
        return KDJ(k: kValues, d: dValues, j: jValues)
    }

    // MARK: - RSI (6, 12, 24)

    /// Wilder 平滑 RSI
    static func rsi(_ bars: [KLineBar], period: Int) -> [Double?] {
        var result = [Double?](repeating: nil, count: bars.count)
        guard bars.count > 1, period > 0 else { return result }
        var avgGain = 0.0
        var avgLoss = 0.0
        for index in 1..<bars.count {
            let change = bars[index].close - bars[index - 1].close
            let gain = max(change, 0)
            let loss = max(-change, 0)
            if index <= period {
                avgGain += gain / Double(period)
                avgLoss += loss / Double(period)
                if index == period {
                    result[index] = avgLoss == 0 ? 100 : 100 - 100 / (1 + avgGain / avgLoss)
                }
            } else {
                avgGain = (avgGain * Double(period - 1) + gain) / Double(period)
                avgLoss = (avgLoss * Double(period - 1) + loss) / Double(period)
                result[index] = avgLoss == 0 ? 100 : 100 - 100 / (1 + avgGain / avgLoss)
            }
        }
        return result
    }
}

// MARK: - 图表指标选项

/// 主图叠加指标（MA / BOLL）。
enum MainIndicator: String, CaseIterable, Identifiable {
    case ma = "MA"
    case boll = "BOLL"
    case none = "无"

    var id: String { rawValue }
}

/// 副图指标（VOL/MACD/KDJ/RSI）。
enum SubIndicator: String, CaseIterable, Identifiable {
    case volume = "VOL"
    case macd = "MACD"
    case kdj = "KDJ"
    case rsi = "RSI"

    var id: String { rawValue }
}
