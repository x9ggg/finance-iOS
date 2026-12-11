import Foundation

enum PaperSizing: String, CaseIterable, Identifiable, Sendable {
    case quarter
    case third
    case half
    case all

    var id: String { rawValue }

    var fraction: Double {
        switch self {
        case .quarter: return 0.25
        case .third: return 1.0 / 3.0
        case .half: return 0.5
        case .all: return 1.0
        }
    }
}

enum PaperOrderSizing {
    static let lotSize = 100

    /// Maximum round-lot (100-share) quantity affordable with `availableCash` (after commissions/transfer fee)
    /// for `.buy`, or available unlocked position shares rounded down to 100-share lots for `.sell`.
    static func maximumQuantity(
        side: PaperOrderSide,
        market: Market,
        limitPrice: Double?,
        availableCash: Double,
        availablePositionShares: Int
    ) -> Int {
        guard let limitPrice, limitPrice.isFinite, limitPrice > 0 else { return 0 }
        if side == .sell {
            return max(0, availablePositionShares) / lotSize * lotSize
        }
        guard availableCash.isFinite, availableCash > 0 else { return 0 }
        var lots = Int(availableCash / (limitPrice * Double(lotSize)))
        while lots > 0 {
            let shares = lots * lotSize
            let fees = PaperTradingFees.calculate(
                side: .buy,
                market: market,
                price: limitPrice,
                quantity: shares
            )
            if limitPrice * Double(shares) + fees.total <= availableCash {
                return shares
            }
            lots -= 1
        }
        return 0
    }

    /// Fractional position sizing (`1/4`, `1/3`, `1/2`, `all`) in 100-share lots.
    /// Guarantees at least 1 lot when `maximumQuantity >= 100`, or `0` when unaffordable.
    static func sizedQuantity(for sizing: PaperSizing, maximumQuantity: Int) -> Int {
        let lots = max(0, maximumQuantity) / lotSize
        guard lots > 0 else { return 0 }
        let selectedLots = sizing == .all
            ? lots
            : Int((Double(lots) * sizing.fraction).rounded(.down))
        return max(1, selectedLots) * lotSize
    }

    /// Fee-inclusive cash debit for `.buy` or fee-deducted net proceeds for `.sell`.
    static func estimatedTotal(
        side: PaperOrderSide,
        market: Market,
        limitPrice: Double?,
        quantity: Int
    ) -> Double? {
        guard let limitPrice, limitPrice.isFinite, limitPrice > 0, quantity > 0 else { return nil }
        let gross = limitPrice * Double(quantity)
        let fees = PaperTradingFees.calculate(
            side: side,
            market: market,
            price: limitPrice,
            quantity: quantity
        )
        return side == .buy ? gross + fees.total : gross - fees.total
    }

    /// Adjusts a limit price by `delta`, clamped to a minimum tick of `0.01` and rounded to 2 decimal places.
    static func adjustedLimitPrice(_ current: Double?, by delta: Double) -> Double? {
        guard let current, current.isFinite else { return nil }
        let adjusted = ((current + delta) * 100).rounded() / 100
        return max(0.01, adjusted)
    }
}

extension PaperMarketSnapshot {
    /// Converts a real market `Quote` into an order-evaluation snapshot, returning `nil`
    /// whenever `lastPrice` is absent, zero, negative, or non-finite (never substituting `0`).
    init?(quote: Quote) {
        guard let lastPrice = quote.lastPrice, lastPrice.isFinite, lastPrice > 0 else { return nil }
        self.init(
            security: quote.security,
            name: quote.name,
            lastPrice: lastPrice,
            previousClose: quote.prevClose,
            observedAt: quote.observation?.observedAt ?? quote.observation?.receivedAt ?? Date()
        )
    }
}

private let paperMoneyFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.usesGroupingSeparator = true
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    return formatter
}()

func paperMoney(_ value: Double) -> String {
    "¥" + (paperMoneyFormatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value))
}

func paperSignedMoney(_ value: Double) -> String {
    let sign = value > 0 ? "+" : ""
    return sign + paperMoney(value)
}

func paperPrice(_ value: Double, market: Market) -> String {
    String(format: "%.\(market.priceDecimals)f", value)
}
