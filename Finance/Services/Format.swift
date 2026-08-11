import SwiftUI

extension DateFormatter {
    /// 服务端固定格式日期的解析/生成器：必须锁定 en_US_POSIX + 公历，
    /// 否则设备使用佛历/和历时 yyyy 会按当地历法解释（Apple QA1480），
    /// 导致请求参数生成错误日期、响应日期解析成错误 Date。
    static func serverFormat(_ format: String, timeZone: TimeZone?) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = format
        if let timeZone = timeZone {
            formatter.timeZone = timeZone
        }
        return formatter
    }
}

/// 数值格式化工具，统一价格、数量、金额与涨跌展示。
enum Format {

    /// 价格：按市场小数位（沪深 2 位、港股 3 位）
    static func price(_ value: Double?, market: Market) -> String {
        guard let value = value else { return "--" }
        return String(format: "%.\(market.priceDecimals)f", value)
    }

    /// 涨跌额（带符号）
    static func change(_ value: Double?, market: Market) -> String {
        guard let value = value else { return "--" }
        let sign = value > 0 ? "+" : ""
        return sign + String(format: "%.\(market.priceDecimals)f", value)
    }

    /// 涨跌幅（带符号百分比）
    static func percent(_ value: Double?) -> String {
        guard let value = value else { return "--" }
        let sign = value > 0 ? "+" : ""
        return sign + String(format: "%.2f%%", value)
    }

    /// 不带符号的百分比（换手率等）
    static func rate(_ value: Double?) -> String {
        guard let value = value else { return "--" }
        return String(format: "%.2f%%", value)
    }

    /// 大数缩写：万 / 亿（成交量、成交额、市值）
    static func bigNumber(_ value: Double?) -> String {
        guard let value = value else { return "--" }
        let absValue = abs(value)
        switch absValue {
        case 1e12...: return String(format: "%.2f万亿", value / 1e12)
        case 1e8...: return String(format: "%.2f亿", value / 1e8)
        case 1e4...: return String(format: "%.2f万", value / 1e4)
        default: return String(format: "%.0f", value)
        }
    }

    /// 成交量：沪深按手显示（1手=100股），港美股按股显示
    static func volumeInLots(_ shares: Double?, market: Market = .sh) -> String {
        guard let shares = shares else { return "--" }
        switch market {
        case .sh, .sz: return bigNumber(shares / 100) + "手"
        case .hk, .us: return bigNumber(shares) + "股"
        }
    }

    static func ratio(_ value: Double?, decimals: Int = 2) -> String {
        guard let value = value else { return "--" }
        return String(format: "%.\(decimals)f", value)
    }
    static func shortTime(_ date: Date) -> String {
        DateFormatter.serverFormat("HH:mm:ss", timeZone: .current).string(from: date)
    }
    static func provenance(_ observation: SourceObservation?) -> String? {
        guard let observation else { return nil }
        return "\(observation.source.displayName) · \(shortTime(observation.receivedAt))"
    }
}

/// 涨跌配色始终先经用户选定的红绿约定路由，再落到外观自适应的设计令牌。
enum UpDownColor {
    static let flat = DesignTokens.flat

    private static var convention: GainLossConvention {
        let raw = UserDefaults.standard.string(forKey: "gainLossConvention")
        return GainLossConvention(rawValue: raw ?? "") ?? .redUpGreenDown
    }

    static var up: Color { color(for: convention.role(for: 1)) }
    static var down: Color { color(for: convention.role(for: -1)) }

    static func for_(_ value: Double?) -> Color {
        color(for: convention.role(for: value))
    }

    /// 基于两个价格比较（如现价 vs 昨收）
    static func comparing(_ price: Double?, to reference: Double?) -> Color {
        guard let price, let reference else { return flat }
        return for_(price - reference)
    }

    private static func color(for role: GainLossColorRole) -> Color {
        DesignTokens.gainLossColor(for: role)
    }
}
