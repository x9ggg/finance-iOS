import XCTest
@testable import Finance

final class TencentAshareQuoteContractTests: XCTestCase {
    func testSanitizedSnapshotNormalizesPriceUnitsAndProvenance() throws {
        let fixtureURL = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "tencent-a-share-quote", withExtension: "txt")
        )
        let data = try Data(contentsOf: fixtureURL)
        let security = SecurityID(market: .sh, code: "600000")
        let receivedAt = try XCTUnwrap(
            ISO8601DateFormatter().date(from: "2026-07-31T02:30:02Z")
        )

        let quotes = try TencentQuoteSnapshotParser.parse(
            data: data,
            requested: [security],
            receivedAt: receivedAt
        )
        let quote = try XCTUnwrap(quotes.first)
        let observation = try XCTUnwrap(quote.observation)

        XCTAssertEqual(quote.security, security)
        XCTAssertEqual(quote.name, "Sample Bank")
        XCTAssertEqual(try XCTUnwrap(quote.lastPrice), 10.25, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(quote.prevClose), 10.00, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(quote.changePercent), 2.50, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(quote.volume), 123_400, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(quote.amount), 98_760_000, accuracy: 0.000_001)
        XCTAssertEqual(observation.source, .tencent)
        XCTAssertEqual(observation.observedAt, receivedAt.addingTimeInterval(-2))
        XCTAssertEqual(observation.receivedAt, receivedAt)
        XCTAssertEqual(observation.delay, .bestEffort)
        XCTAssertEqual(observation.freshness, .fresh)
        XCTAssertEqual(observation.marketStatus, .open)
    }
}
