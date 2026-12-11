import Foundation

enum PaperOrderSide: String, Codable, CaseIterable {
    case buy
    case sell
}

enum PaperOrderStatus: String, Codable {
    case pending
    case filled
    case cancelled
}

struct PaperMarketSnapshot: Codable, Equatable {
    let security: SecurityID
    let name: String
    let lastPrice: Double
    let previousClose: Double?
    let observedAt: Date
}

struct PaperOrder: Identifiable, Codable, Equatable {
    let id: UUID
    let createdAt: Date
    let side: PaperOrderSide
    let security: SecurityID
    let name: String
    let limitPrice: Double
    let quantity: Int
    var status: PaperOrderStatus
    var filledPrice: Double?
    var filledAt: Date?
    var fees: Double?

    var amount: Double {
        (filledPrice ?? limitPrice) * Double(quantity)
    }
}

struct PaperFill: Identifiable, Codable, Equatable {
    let id: UUID
    let orderID: UUID
    let filledAt: Date
    let side: PaperOrderSide
    let security: SecurityID
    let name: String
    let price: Double
    let quantity: Int
    let fees: Double

    var amount: Double { price * Double(quantity) }
}

struct PaperPosition: Identifiable, Codable, Equatable {
    var security: SecurityID
    var name: String
    var quantity: Int
    var averageCost: Double

    var id: String { security.id }
}

struct PaperEquityPoint: Identifiable, Codable, Equatable {
    let date: Date
    let totalAssets: Double

    var id: Date { date }
}

struct PaperAccountSnapshot: Codable, Equatable {
    var cash: Double
    var positions: [PaperPosition]
    var orders: [PaperOrder]
    var fills: [PaperFill]
    var equityHistory: [PaperEquityPoint]
    var marketSnapshots: [SecurityID: PaperMarketSnapshot]

    /// Deterministic oldest-to-newest execution sequence preserving head-insertion
    /// tie-breaking when multiple pending orders fill on the same snapshot timestamp.
    var chronologicalFills: [PaperFill] {
        fills.reversed()
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.filledAt != rhs.element.filledAt {
                    return lhs.element.filledAt < rhs.element.filledAt
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}

struct PaperFeeBreakdown: Equatable {
    let commission: Double
    let transferFee: Double
    let stampTax: Double

    var total: Double { commission + transferFee + stampTax }
}

enum PaperTradingFees {
    static let commissionRate = 0.00025
    static let minimumCommission = 5.0
    static let stampTaxRate = 0.0005
    static let transferFeeRate = 0.00001

    static func calculate(
        side: PaperOrderSide,
        market: Market,
        price: Double,
        quantity: Int
    ) -> PaperFeeBreakdown {
        let amount = price * Double(quantity)
        let commission = max(minimumCommission, amount * commissionRate)
        let transferFee = market == .sh || market == .sz ? amount * transferFeeRate : 0
        let stampTax = side == .sell ? amount * stampTaxRate : 0
        return PaperFeeBreakdown(
            commission: commission,
            transferFee: transferFee,
            stampTax: stampTax
        )
    }
}

enum PaperTradingError: Error, Equatable, LocalizedError {
    case invalidPrice
    case quantityMustBeWholeLots
    case unsupportedMarket
    case insufficientCash(required: Double, available: Double)
    case insufficientPosition(required: Int, available: Int)
    case orderNotFound
    case orderNotPending
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidPrice:
            return String(localized: "限价必须大于零")
        case .quantityMustBeWholeLots:
            return String(localized: "数量必须是整手（100 股的整数倍）")
        case .unsupportedMarket:
            return String(localized: "模拟盘当前仅支持沪深 A 股")
        case .insufficientCash(let required, let available):
            return String(
                format: String(localized: "资金不足：需要 %.2f，可用 %.2f"),
                required,
                available
            )
        case .insufficientPosition(let required, let available):
            return String(
                format: String(localized: "持仓不足：需要 %lld 股，可卖 %lld 股"),
                required,
                available
            )
        case .orderNotFound:
            return String(localized: "未找到该委托")
        case .orderNotPending:
            return String(localized: "只有挂起中的委托可以撤销")
        case .storageUnavailable:
            return String(localized: "模拟账户存储不可用，请在数据来源与限制中重置账户")
        }
    }
}

struct PaperPositionValuation: Equatable {
    let currentPrice: Double?
    let marketValue: Double?
    let portfolioWeight: Double?
    let profitLoss: Double?
    let profitLossPercent: Double?
}

/// A deterministic, local-only paper account. Callers feed market snapshots into this
/// type; it has no dependency on a repository, provider, URL session, or response parser.
@MainActor
final class PaperTradingAccount: ObservableObject {
    static let initialCash = 1_000_000.0

    @Published private var stored: PaperAccountSnapshot
    @Published private(set) var storageError: String?

    private let storageURL: URL
    private let calendar: Calendar
    private let now: () -> Date

    init(
        storageURL: URL = PaperTradingAccount.defaultStorageURL,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.storageURL = storageURL
        self.calendar = calendar
        self.now = now

        if FileManager.default.fileExists(atPath: storageURL.path) {
            do {
                let data = try Data(contentsOf: storageURL)
                stored = try JSONDecoder().decode(PaperAccountSnapshot.self, from: data)
                storageError = nil
            } catch {
                stored = Self.freshSnapshot(at: now(), calendar: calendar)
                storageError = String(localized: "模拟账户文件损坏，账户已锁定且未被重置。请前往数据来源与限制确认重置。")
            }
        } else {
            stored = Self.freshSnapshot(at: now(), calendar: calendar)
            storageError = nil
            do {
                try Self.write(stored, to: storageURL)
            } catch {
                storageError = String(
                    format: String(localized: "模拟账户无法保存：%@"),
                    error.localizedDescription
                )
            }
        }
    }

    var snapshot: PaperAccountSnapshot { stored }
    var cash: Double { stored.cash }
    var positions: [PaperPosition] { stored.positions }
    var orders: [PaperOrder] { stored.orders }
    var fills: [PaperFill] { stored.fills }
    var chronologicalFills: [PaperFill] { stored.chronologicalFills }
    var equityHistory: [PaperEquityPoint] { stored.equityHistory }

    var pendingBuyReservedCash: Double {
        stored.orders
            .filter { $0.side == .buy && $0.status == .pending }
            .reduce(0) { result, order in
                result + order.amount + PaperTradingFees.calculate(
                    side: .buy,
                    market: order.security.market,
                    price: order.limitPrice,
                    quantity: order.quantity
                ).total
            }
    }

    var availableCashForOrders: Double {
        max(0, cash - pendingBuyReservedCash)
    }

    var positionMarketValue: Double? {
        Self.marketValue(in: stored)
    }

    var totalAssets: Double? {
        guard let marketValue = Self.marketValue(in: stored) else { return nil }
        return stored.cash + marketValue
    }

    var totalProfitLoss: Double? {
        totalAssets.map { $0 - Self.initialCash }
    }

    var todayProfitLoss: Double? {
        guard !stored.positions.isEmpty else { return 0 }
        var result = 0.0
        for position in stored.positions {
            guard let quote = stored.marketSnapshots[position.security],
                  let previousClose = quote.previousClose else { return nil }
            result += Double(position.quantity) * (quote.lastPrice - previousClose)
        }
        return result
    }

    var todayProfitLossPercent: Double? {
        guard let todayProfitLoss, let totalAssets else { return nil }
        let previousAssets = totalAssets - todayProfitLoss
        guard previousAssets != 0 else { return nil }
        return todayProfitLoss / previousAssets * 100
    }

    func order(id: UUID) -> PaperOrder? {
        stored.orders.first(where: { $0.id == id })
    }

    func currentSnapshot(for security: SecurityID) -> PaperMarketSnapshot? {
        stored.marketSnapshots[security]
    }

    func availablePositionQuantity(for security: SecurityID) -> Int {
        let holding = stored.positions.first(where: { $0.security == security })?.quantity ?? 0
        let reserved = stored.orders
            .filter { $0.security == security && $0.side == .sell && $0.status == .pending }
            .reduce(0) { $0 + $1.quantity }
        return max(0, holding - reserved)
    }

    func valuation(for position: PaperPosition) -> PaperPositionValuation {
        guard let current = stored.marketSnapshots[position.security]?.lastPrice else {
            return PaperPositionValuation(
                currentPrice: nil,
                marketValue: nil,
                portfolioWeight: nil,
                profitLoss: nil,
                profitLossPercent: nil
            )
        }
        let value = current * Double(position.quantity)
        let cost = position.averageCost * Double(position.quantity)
        let profit = value - cost
        let percent = cost == 0 ? nil : profit / cost * 100
        let weight = totalAssets.flatMap { $0 == 0 ? nil : value / $0 * 100 }
        return PaperPositionValuation(
            currentPrice: current,
            marketValue: value,
            portfolioWeight: weight,
            profitLoss: profit,
            profitLossPercent: percent
        )
    }

    @discardableResult
    func submit(
        side: PaperOrderSide,
        security: SecurityID,
        name: String,
        limitPrice: Double,
        quantity: Int,
        snapshot: PaperMarketSnapshot?
    ) throws -> PaperOrder {
        try ensureStorageAvailable()
        guard limitPrice.isFinite, limitPrice > 0 else { throw PaperTradingError.invalidPrice }
        guard quantity > 0, quantity.isMultiple(of: 100) else {
            throw PaperTradingError.quantityMustBeWholeLots
        }
        guard security.market == .sh || security.market == .sz else {
            throw PaperTradingError.unsupportedMarket
        }

        switch side {
        case .buy:
            let fees = PaperTradingFees.calculate(
                side: .buy,
                market: security.market,
                price: limitPrice,
                quantity: quantity
            )
            let required = limitPrice * Double(quantity) + fees.total
            let available = availableCashForOrders
            guard required <= available else {
                throw PaperTradingError.insufficientCash(required: required, available: available)
            }
        case .sell:
            let available = availablePositionQuantity(for: security)
            guard quantity <= available else {
                throw PaperTradingError.insufficientPosition(required: quantity, available: available)
            }
        }

        let createdAt = snapshot?.observedAt ?? now()
        let id = UUID()
        try update { working in
            let order = PaperOrder(
                id: id,
                createdAt: createdAt,
                side: side,
                security: security,
                name: name,
                limitPrice: limitPrice,
                quantity: quantity,
                status: .pending,
                filledPrice: nil,
                filledAt: nil,
                fees: nil
            )
            working.orders.insert(order, at: 0)
            if let snapshot {
                working.marketSnapshots[security] = snapshot
                Self.matchPendingOrders(for: security, snapshot: snapshot, in: &working)
            }
            Self.recordEquity(at: createdAt, in: &working, calendar: calendar)
        }
        return order(id: id)!
    }

    func ingest(_ snapshot: PaperMarketSnapshot) throws {
        try ensureStorageAvailable()
        guard snapshot.lastPrice.isFinite, snapshot.lastPrice > 0 else {
            throw PaperTradingError.invalidPrice
        }
        try update { working in
            working.marketSnapshots[snapshot.security] = snapshot
            Self.matchPendingOrders(for: snapshot.security, snapshot: snapshot, in: &working)
            Self.recordEquity(at: snapshot.observedAt, in: &working, calendar: calendar)
        }
    }

    /// Records an explicit absence supplied by the caller. This never invents a price:
    /// affected current-value fields become unavailable until a later real snapshot arrives.
    func markMarketDataUnavailable(for securities: Set<SecurityID>) throws {
        try ensureStorageAvailable()
        guard !securities.isEmpty else { return }
        try update { working in
            for security in securities {
                working.marketSnapshots.removeValue(forKey: security)
            }
        }
    }

    func cancel(orderID: UUID) throws {
        try ensureStorageAvailable()
        guard let existing = order(id: orderID) else { throw PaperTradingError.orderNotFound }
        guard existing.status == .pending else { throw PaperTradingError.orderNotPending }
        try update { working in
            guard let index = working.orders.firstIndex(where: { $0.id == orderID }) else { return }
            working.orders[index].status = .cancelled
            Self.recordEquity(at: now(), in: &working, calendar: calendar)
        }
    }

    func reset() throws {
        let replacement = Self.freshSnapshot(at: now(), calendar: calendar)
        try Self.write(replacement, to: storageURL)
        stored = replacement
        storageError = nil
    }

    private func ensureStorageAvailable() throws {
        guard storageError == nil else { throw PaperTradingError.storageUnavailable }
    }

    private func update(_ mutation: (inout PaperAccountSnapshot) throws -> Void) throws {
        var working = stored
        try mutation(&working)
        do {
            try Self.write(working, to: storageURL)
            stored = working
        } catch {
            storageError = String(
                format: String(localized: "模拟账户无法保存：%@"),
                error.localizedDescription
            )
            throw PaperTradingError.storageUnavailable
        }
    }

    private static func marketValue(in snapshot: PaperAccountSnapshot) -> Double? {
        guard !snapshot.positions.isEmpty else { return 0 }
        var value = 0.0
        for position in snapshot.positions {
            guard let price = snapshot.marketSnapshots[position.security]?.lastPrice else { return nil }
            value += price * Double(position.quantity)
        }
        return value
    }

    private static func matchPendingOrders(
        for security: SecurityID,
        snapshot: PaperMarketSnapshot,
        in state: inout PaperAccountSnapshot
    ) {
        let matchingIndices = state.orders.indices
            .filter { state.orders[$0].security == security && state.orders[$0].status == .pending }
            .sorted { state.orders[$0].createdAt < state.orders[$1].createdAt }

        for index in matchingIndices {
            let order = state.orders[index]
            let executable = order.side == .buy
                ? order.limitPrice >= snapshot.lastPrice
                : order.limitPrice <= snapshot.lastPrice
            guard executable else { continue }

            let fees = PaperTradingFees.calculate(
                side: order.side,
                market: security.market,
                price: snapshot.lastPrice,
                quantity: order.quantity
            )
            let gross = snapshot.lastPrice * Double(order.quantity)

            switch order.side {
            case .buy:
                guard gross + fees.total <= state.cash else { continue }
                state.cash -= gross + fees.total
                if let positionIndex = state.positions.firstIndex(where: { $0.security == security }) {
                    let existing = state.positions[positionIndex]
                    let oldCost = existing.averageCost * Double(existing.quantity)
                    let newQuantity = existing.quantity + order.quantity
                    state.positions[positionIndex].quantity = newQuantity
                    state.positions[positionIndex].averageCost = (oldCost + gross + fees.total) / Double(newQuantity)
                    state.positions[positionIndex].name = snapshot.name
                } else {
                    state.positions.append(PaperPosition(
                        security: security,
                        name: snapshot.name,
                        quantity: order.quantity,
                        averageCost: (gross + fees.total) / Double(order.quantity)
                    ))
                }
            case .sell:
                guard let positionIndex = state.positions.firstIndex(where: { $0.security == security }),
                      state.positions[positionIndex].quantity >= order.quantity else { continue }
                state.cash += gross - fees.total
                state.positions[positionIndex].quantity -= order.quantity
                if state.positions[positionIndex].quantity == 0 {
                    state.positions.remove(at: positionIndex)
                }
            }

            state.orders[index].status = .filled
            state.orders[index].filledPrice = snapshot.lastPrice
            state.orders[index].filledAt = snapshot.observedAt
            state.orders[index].fees = fees.total
            state.fills.insert(PaperFill(
                id: UUID(),
                orderID: order.id,
                filledAt: snapshot.observedAt,
                side: order.side,
                security: security,
                name: snapshot.name,
                price: snapshot.lastPrice,
                quantity: order.quantity,
                fees: fees.total
            ), at: 0)
        }

        state.positions.sort { lhs, rhs in
            lhs.security.id < rhs.security.id
        }
    }

    private static func recordEquity(
        at date: Date,
        in state: inout PaperAccountSnapshot,
        calendar: Calendar
    ) {
        guard let holdings = marketValue(in: state) else { return }
        let day = calendar.startOfDay(for: date)
        let point = PaperEquityPoint(date: day, totalAssets: state.cash + holdings)
        if let index = state.equityHistory.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: day) }) {
            state.equityHistory[index] = point
        } else {
            state.equityHistory.append(point)
            state.equityHistory.sort { $0.date < $1.date }
        }
    }

    private static func freshSnapshot(at date: Date, calendar: Calendar) -> PaperAccountSnapshot {
        PaperAccountSnapshot(
            cash: initialCash,
            positions: [],
            orders: [],
            fills: [],
            equityHistory: [
                PaperEquityPoint(date: calendar.startOfDay(for: date), totalAssets: initialCash)
            ],
            marketSnapshots: [:]
        )
    }

    private static func write(_ snapshot: PaperAccountSnapshot, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    nonisolated private static var defaultStorageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("paper-trading-account.json")
    }
}
