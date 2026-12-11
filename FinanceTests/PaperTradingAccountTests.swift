import XCTest
@testable import Finance

@MainActor
final class PaperTradingAccountTests: XCTestCase {
    private let security = SecurityID(market: .sz, code: "000001")
    private let shSecurity = SecurityID(market: .sh, code: "600000")

    func testFeeScheduleIncludesMinimumCommissionTransferFeeAndSellStampTax() {
        let minimumBuy = PaperTradingFees.calculate(
            side: .buy,
            market: .sz,
            price: 10,
            quantity: 100
        )
        XCTAssertEqual(minimumBuy.commission, 5, accuracy: 0.000_001)
        XCTAssertEqual(minimumBuy.transferFee, 0.01, accuracy: 0.000_001)
        XCTAssertEqual(minimumBuy.stampTax, 0, accuracy: 0.000_001)
        XCTAssertEqual(minimumBuy.total, 5.01, accuracy: 0.000_001)

        let largeSell = PaperTradingFees.calculate(
            side: .sell,
            market: .sh,
            price: 100,
            quantity: 10_000
        )
        XCTAssertEqual(largeSell.commission, 250, accuracy: 0.000_001)
        XCTAssertEqual(largeSell.transferFee, 10, accuracy: 0.000_001)
        XCTAssertEqual(largeSell.stampTax, 500, accuracy: 0.000_001)
        XCTAssertEqual(largeSell.total, 760, accuracy: 0.000_001)
    }

    func testBuyMatchingUsesSnapshotPriceAndLaterSnapshotActivatesPendingOrder() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let account = makeAccount(now: now)

        let pending = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 10.2, previousClose: 10, at: now)
        )
        XCTAssertEqual(pending.status, .pending)
        XCTAssertTrue(account.fills.isEmpty)

        try account.ingest(
            snapshot(security: security, name: "Ping An Bank", price: 9.8, previousClose: 10, at: now.addingTimeInterval(60))
        )

        XCTAssertEqual(account.orders.first(where: { $0.id == pending.id })?.status, .filled)
        XCTAssertEqual(account.orders.first(where: { $0.id == pending.id })?.filledPrice, 9.8)
        XCTAssertEqual(account.fills.last?.price, 9.8, "The fill must use the fed quote, never the typed limit")
        XCTAssertEqual(account.positions.first?.quantity, 100)
    }

    func testBuyAndSellBothMatchAtEqualBoundary() throws {
        let now = Date(timeIntervalSince1970: 1_800_100_000)
        let account = makeAccount(now: now)
        let equalBuy = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 200,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 10, previousClose: 9.5, at: now)
        )
        XCTAssertEqual(account.order(id: equalBuy.id)?.status, .filled)

        let equalSell = try account.submit(
            side: .sell,
            security: security,
            name: "Ping An Bank",
            limitPrice: 11,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 11, previousClose: 10, at: now.addingTimeInterval(1))
        )
        XCTAssertEqual(account.order(id: equalSell.id)?.status, .filled)
        XCTAssertEqual(account.order(id: equalSell.id)?.filledPrice, 11)
        XCTAssertEqual(account.positions.first?.quantity, 100)
    }

    func testNonExecutableSellStaysPendingUntilPriceReachesLimit() throws {
        let now = Date(timeIntervalSince1970: 1_800_200_000)
        let account = makeAccount(now: now)
        _ = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 10, previousClose: 10, at: now)
        )

        let sell = try account.submit(
            side: .sell,
            security: security,
            name: "Ping An Bank",
            limitPrice: 12,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 11.9, previousClose: 10, at: now.addingTimeInterval(1))
        )
        XCTAssertEqual(account.order(id: sell.id)?.status, .pending)

        try account.ingest(
            snapshot(security: security, name: "Ping An Bank", price: 12.1, previousClose: 10, at: now.addingTimeInterval(2))
        )
        XCTAssertEqual(account.order(id: sell.id)?.status, .filled)
        XCTAssertEqual(account.order(id: sell.id)?.filledPrice, 12.1)
        XCTAssertTrue(account.positions.isEmpty)
    }

    func testCashAndPositionBookkeepingConserveTradeValueAndFees() throws {
        let now = Date(timeIntervalSince1970: 1_800_300_000)
        let account = makeAccount(now: now)
        let buyFees = PaperTradingFees.calculate(side: .buy, market: .sh, price: 10, quantity: 1_000)

        _ = try account.submit(
            side: .buy,
            security: shSecurity,
            name: "Test Security",
            limitPrice: 11,
            quantity: 1_000,
            snapshot: snapshot(security: shSecurity, name: "Test Security", price: 10, previousClose: 9.8, at: now)
        )
        XCTAssertEqual(account.cash, PaperTradingAccount.initialCash - 10_000 - buyFees.total, accuracy: 0.000_001)
        XCTAssertEqual(account.positions.first?.averageCost ?? 0, (10_000 + buyFees.total) / 1_000, accuracy: 0.000_001)

        let sellFees = PaperTradingFees.calculate(side: .sell, market: .sh, price: 12, quantity: 400)
        _ = try account.submit(
            side: .sell,
            security: shSecurity,
            name: "Test Security",
            limitPrice: 11,
            quantity: 400,
            snapshot: snapshot(security: shSecurity, name: "Test Security", price: 12, previousClose: 11, at: now.addingTimeInterval(60))
        )
        XCTAssertEqual(
            account.cash,
            PaperTradingAccount.initialCash - 10_000 - buyFees.total + 4_800 - sellFees.total,
            accuracy: 0.000_001
        )
        XCTAssertEqual(account.positions.first?.quantity, 600)
    }

    func testWholeLotCashHoldingAndReservationRejectionsAreExplicit() throws {
        let now = Date(timeIntervalSince1970: 1_800_400_000)
        let account = makeAccount(now: now)

        XCTAssertThrowsError(try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 99,
            snapshot: nil
        )) { error in
            XCTAssertEqual(error as? PaperTradingError, .quantityMustBeWholeLots)
        }
        XCTAssertThrowsError(try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 20_000,
            quantity: 100,
            snapshot: nil
        )) { error in
            guard case .insufficientCash = error as? PaperTradingError else {
                return XCTFail("Expected an explicit insufficient-cash error, got \(error)")
            }
        }

        _ = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 10, previousClose: 10, at: now)
        )
        XCTAssertThrowsError(try account.submit(
            side: .sell,
            security: security,
            name: "Ping An Bank",
            limitPrice: 12,
            quantity: 200,
            snapshot: nil
        )) { error in
            guard case .insufficientPosition = error as? PaperTradingError else {
                return XCTFail("Expected an explicit insufficient-position error, got \(error)")
            }
        }

        _ = try account.submit(
            side: .sell,
            security: security,
            name: "Ping An Bank",
            limitPrice: 12,
            quantity: 100,
            snapshot: nil
        )
        XCTAssertThrowsError(try account.submit(
            side: .sell,
            security: security,
            name: "Ping An Bank",
            limitPrice: 12,
            quantity: 100,
            snapshot: nil
        )) { error in
            guard case .insufficientPosition = error as? PaperTradingError else {
                return XCTFail("Pending sell quantities must reserve holdings")
            }
        }
    }

    func testPendingOrderCanBeCancelled() throws {
        let account = makeAccount(now: Date(timeIntervalSince1970: 1_800_500_000))
        let order = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 9,
            quantity: 100,
            snapshot: nil
        )
        try account.cancel(orderID: order.id)
        XCTAssertEqual(account.order(id: order.id)?.status, .cancelled)
        XCTAssertThrowsError(try account.cancel(orderID: order.id)) { error in
            XCTAssertEqual(error as? PaperTradingError, .orderNotPending)
        }
    }

    func testPersistenceRoundTripRestoresEquivalentAccount() throws {
        let now = Date(timeIntervalSince1970: 1_800_600_000)
        let url = temporaryURL()
        let account = PaperTradingAccount(storageURL: url, now: { now })
        _ = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 10, previousClose: 9, at: now)
        )

        let restored = PaperTradingAccount(storageURL: url, now: { now })
        XCTAssertNil(restored.storageError)
        XCTAssertEqual(restored.snapshot, account.snapshot)
    }

    func testCorruptStorageRemainsVisibleAndIsNotSilentlyOverwritten() throws {
        let url = temporaryURL()
        try Data("not json".utf8).write(to: url)
        let before = try Data(contentsOf: url)

        let account = PaperTradingAccount(storageURL: url)

        XCTAssertNotNil(account.storageError)
        XCTAssertEqual(try Data(contentsOf: url), before)
        XCTAssertThrowsError(try account.cancel(orderID: UUID())) { error in
            XCTAssertEqual(error as? PaperTradingError, .storageUnavailable)
        }
    }

    func testExplicitMarketDataAbsenceClearsCurrentValuesWithoutInventingFallback() throws {
        let now = Date(timeIntervalSince1970: 1_800_650_000)
        let account = makeAccount(now: now)
        _ = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 100,
            snapshot: snapshot(
                security: security,
                name: "Ping An Bank",
                price: 10,
                previousClose: 9.8,
                at: now
            )
        )
        XCTAssertNotNil(account.valuation(for: try XCTUnwrap(account.positions.first)).currentPrice)

        try account.markMarketDataUnavailable(for: [security])

        let position = try XCTUnwrap(account.positions.first)
        XCTAssertNil(account.valuation(for: position).currentPrice)
        XCTAssertNil(account.valuation(for: position).marketValue)
        XCTAssertNil(account.totalAssets)
        XCTAssertEqual(account.orders.first?.status, .filled)
    }

    func testEquitySameDayOverwritesAndProfitLossFormulasUseFedSnapshots() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = Date(timeIntervalSince1970: 1_800_700_000)
        let account = makeAccount(now: day, calendar: calendar)
        _ = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10,
            quantity: 100,
            snapshot: snapshot(security: security, name: "Ping An Bank", price: 10, previousClose: 9.5, at: day)
        )
        let countAfterFill = account.equityHistory.count

        try account.ingest(snapshot(security: security, name: "Ping An Bank", price: 12, previousClose: 11, at: day.addingTimeInterval(3_600)))

        XCTAssertEqual(account.equityHistory.count, countAfterFill, "A second snapshot on the same natural day must replace the point")
        XCTAssertEqual(account.todayProfitLoss ?? .nan, 100, accuracy: 0.000_001)
        XCTAssertEqual(
            account.totalProfitLoss ?? .nan,
            (account.totalAssets ?? .nan) - PaperTradingAccount.initialCash,
            accuracy: 0.000_001
        )
        XCTAssertEqual(account.equityHistory.last?.totalAssets ?? .nan, account.totalAssets ?? .nan, accuracy: 0.000_001)

        try account.ingest(snapshot(security: security, name: "Ping An Bank", price: 13, previousClose: 12, at: day.addingTimeInterval(90_000)))
        XCTAssertEqual(account.equityHistory.count, countAfterFill + 1)
    }

    func testChronologicalFillsPreservesExecutionOrderAcrossIdenticalTimestamps() throws {
        var clock = Date(timeIntervalSince1970: 1_800_800_000)
        let account = PaperTradingAccount(storageURL: temporaryURL(), calendar: Calendar(identifier: .gregorian), now: { clock })

        let firstBuy = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10.50,
            quantity: 100,
            snapshot: nil
        )
        clock = clock.addingTimeInterval(1)
        let secondBuy = try account.submit(
            side: .buy,
            security: security,
            name: "Ping An Bank",
            limitPrice: 10.60,
            quantity: 200,
            snapshot: nil
        )

        let fillTime = clock.addingTimeInterval(60)
        try account.ingest(snapshot(security: security, name: "Ping An Bank", price: 10.00, previousClose: 10.00, at: fillTime))

        XCTAssertEqual(account.fills.count, 2)
        XCTAssertEqual(account.fills[0].filledAt, account.fills[1].filledAt)
        XCTAssertEqual(account.fills.map(\.orderID), [secondBuy.id, firstBuy.id], "Raw fills stay newest-first")
        XCTAssertEqual(account.chronologicalFills.map(\.orderID), [firstBuy.id, secondBuy.id], "chronologicalFills must preserve execution order on identical timestamps")
    }

    func testOrderSizingAccountsForFeesRoundLotsAndQuoteAbsence() throws {
        // Exact gross cash for 1 lot (1,000.00) cannot cover the minimum ¥5 commission + ¥0.01 transfer fee.
        XCTAssertEqual(
            PaperOrderSizing.maximumQuantity(
                side: .buy,
                market: .sz,
                limitPrice: 10.0,
                availableCash: 1_000.0,
                availablePositionShares: 0
            ),
            0
        )
        // Adding ¥5.01 covers 1 lot + minimum commission (¥5) + transfer fee (¥0.01).
        XCTAssertEqual(
            PaperOrderSizing.maximumQuantity(
                side: .buy,
                market: .sz,
                limitPrice: 10.0,
                availableCash: 1_005.01,
                availablePositionShares: 0
            ),
            100
        )
        // Sell maximum rounds unlocked shares down to 100-share round lots.
        XCTAssertEqual(
            PaperOrderSizing.maximumQuantity(
                side: .sell,
                market: .sh,
                limitPrice: 10.0,
                availableCash: 0,
                availablePositionShares: 550
            ),
            500
        )

        // Fractional sizing rounds down to 100-share lots with a 1-lot floor when affordable, or 0 when unaffordable.
        XCTAssertEqual(PaperOrderSizing.sizedQuantity(for: .quarter, maximumQuantity: 0), 0)
        XCTAssertEqual(PaperOrderSizing.sizedQuantity(for: .quarter, maximumQuantity: 100), 100)
        XCTAssertEqual(PaperOrderSizing.sizedQuantity(for: .third, maximumQuantity: 1_000), 300)
        XCTAssertEqual(PaperOrderSizing.sizedQuantity(for: .half, maximumQuantity: 1_000), 500)
        XCTAssertEqual(PaperOrderSizing.sizedQuantity(for: .all, maximumQuantity: 1_000), 1_000)

        let buyEstimate = try XCTUnwrap(
            PaperOrderSizing.estimatedTotal(side: .buy, market: .sz, limitPrice: 10.0, quantity: 100)
        )
        let sellEstimate = try XCTUnwrap(
            PaperOrderSizing.estimatedTotal(side: .sell, market: .sz, limitPrice: 10.0, quantity: 100)
        )
        XCTAssertEqual(buyEstimate, 1_005.01, accuracy: 1e-6)
        XCTAssertEqual(sellEstimate, 994.49, accuracy: 1e-6)
        XCTAssertEqual(PaperOrderSizing.adjustedLimitPrice(0.01, by: -0.05), 0.01)
        XCTAssertEqual(PaperOrderSizing.adjustedLimitPrice(10.0, by: 0.01), 10.01)

        // Absent or zero quote prices must never produce a synthetic PaperMarketSnapshot.
        var missingQuote = Quote(security: security, name: "Ping An Bank")
        XCTAssertNil(PaperMarketSnapshot(quote: missingQuote))
        missingQuote.lastPrice = 0
        XCTAssertNil(PaperMarketSnapshot(quote: missingQuote))
        missingQuote.lastPrice = 10.25
        XCTAssertEqual(PaperMarketSnapshot(quote: missingQuote)?.lastPrice, 10.25)
    }

    private func makeAccount(
        now: Date,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> PaperTradingAccount {
        PaperTradingAccount(storageURL: temporaryURL(), calendar: calendar, now: { now })
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("paper-account-\(UUID().uuidString).json")
    }

    private func snapshot(
        security: SecurityID,
        name: String,
        price: Double,
        previousClose: Double,
        at: Date
    ) -> PaperMarketSnapshot {
        PaperMarketSnapshot(
            security: security,
            name: name,
            lastPrice: price,
            previousClose: previousClose,
            observedAt: at
        )
    }
}
