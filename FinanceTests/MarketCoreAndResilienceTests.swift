import XCTest
import SwiftData
@testable import Finance

final class SecurityIdentifierContractTests: XCTestCase {
    func testProviderSymbolsAndAliasesCollapseToCanonicalSecurityIdentifiers() throws {
        XCTAssertEqual(SecurityID(market: .hk, code: "700"), SecurityID(market: .hk, code: "00700"))
        XCTAssertEqual(SecurityID(market: .us, code: "aapl.oq"), SecurityID(market: .us, code: "AAPL"))
        XCTAssertEqual(SecurityID(market: .us, code: "%5EDJI"), SecurityID(market: .us, code: "DJI"))
        XCTAssertEqual(SecurityID(market: .us, code: "SPX"), SecurityID(market: .us, code: "GSPC"))
        XCTAssertEqual(SecurityID(market: .sh, code: "sh600000"), SecurityID(market: .sh, code: "600000"))
        XCTAssertEqual(SecurityID(market: .sh, code: "sh.600000"), SecurityID(market: .sh, code: "600000"))
        XCTAssertEqual(SecurityID(market: .hk, code: "hk.700"), SecurityID(market: .hk, code: "00700"))

        XCTAssertEqual(try XCTUnwrap(SecurityID.parse("0700.HK")), SecurityID(market: .hk, code: "00700"))
        XCTAssertEqual(try XCTUnwrap(SecurityID.parse("600000.SS")), SecurityID(market: .sh, code: "600000"))
        XCTAssertEqual(try XCTUnwrap(SecurityID.parse("^IXIC")), SecurityID(market: .us, code: "IXIC"))
    }

    func testThreeMarketCurrenciesAndNewYorkDSTAreExplicit() throws {
        XCTAssertEqual(Market.sh.currencyCode, "CNY")
        XCTAssertEqual(Market.hk.currencyCode, "HKD")
        XCTAssertEqual(Market.us.currencyCode, "USD")

        let formatter = ISO8601DateFormatter()
        let winter = try XCTUnwrap(formatter.date(from: "2026-01-15T15:00:00Z"))
        let summer = try XCTUnwrap(formatter.date(from: "2026-07-15T14:00:00Z"))
        XCTAssertEqual(Market.us.exchangeTimeZone.secondsFromGMT(for: winter), -5 * 3600)
        XCTAssertEqual(Market.us.exchangeTimeZone.secondsFromGMT(for: summer), -4 * 3600)
    }

    func testTencentShortNewListingSnapshotDoesNotRequireValuationFields() throws {
        var values = [String](repeating: "", count: 35)
        values[1] = "新股"
        values[3] = "12.34"
        values[4] = "10.00"
        values[5] = "11.00"
        values[30] = "20260803100000"
        values[33] = "13.00"
        values[34] = "10.50"

        let quote = try XCTUnwrap(TencentQuoteSnapshotParser.quote(
            fields: TencentSnapshotFields(values: values),
            security: SecurityID(market: .sh, code: "601234"),
            receivedAt: Date()
        ))
        XCTAssertEqual(quote.lastPrice, 12.34)
        XCTAssertNil(quote.peRatio)
        XCTAssertNil(quote.pbRatio)
    }

    func testIntradayFreshnessUsesTwoMinuteOpenSessionThreshold() throws {
        let formatter = ISO8601DateFormatter()
        let now = try XCTUnwrap(formatter.date(from: "2026-08-03T02:00:00Z"))
        let stale = MinuteChart(
            prevClose: 10,
            points: [.init(time: now.addingTimeInterval(-121), price: 10, avgPrice: nil, volume: 1)],
            market: .sh
        )
        let fresh = MinuteChart(
            prevClose: 10,
            points: [.init(time: now.addingTimeInterval(-120), price: 10, avgPrice: nil, volume: 1)],
            market: .sh
        )
        XCTAssertEqual(stale.freshness(at: now), .stale)
        XCTAssertEqual(fresh.freshness(at: now), .fresh)
    }
}

final class ThreeProviderSnapshotContractTests: XCTestCase {
    func testEastmoneyFixtureNormalizesAShareLotsAndPlaceholderNulls() throws {
        let security = SecurityID(market: .sh, code: "600000")
        let quote = try EastmoneyProvider.parseDetailQuote(
            [
                "f58": "浦发银行", "f43": 10.25, "f44": 10.5, "f45": 9.9,
                "f46": 10.0, "f47": 1234, "f48": 98_760_000,
                "f60": 10.0, "f162": "-", "f167": NSNull(),
            ],
            security: security,
            receivedAt: Date()
        )
        XCTAssertEqual(quote.volume, 123_400)
        XCTAssertEqual(quote.amount, 98_760_000)
        XCTAssertNil(quote.peRatio)
        XCTAssertNil(quote.pbRatio)
        XCTAssertEqual(quote.currencyCode, "CNY")
        XCTAssertEqual(quote.observation?.source, .eastmoney)
    }

    func testYahooFixtureNormalizesUSCurrencyNullsAndTimestamp() throws {
        let security = SecurityID(market: .us, code: "AAPL")
        let now = Date()
        let json: [String: Any] = [
            "chart": [
                "result": [[
                    "meta": [
                        "shortName": "Apple", "regularMarketPrice": 200.25,
                        "chartPreviousClose": 198.0, "regularMarketDayHigh": 201.0,
                        "regularMarketDayLow": 197.5, "regularMarketVolume": 12_345,
                        "regularMarketTime": now.timeIntervalSince1970,
                        "fiftyTwoWeekHigh": NSNull(),
                    ],
                    "indicators": ["quote": [["open": [199.0]]]],
                ]],
            ],
        ]
        let quote = try YahooFinanceProvider.parseChartQuote(
            json,
            security: security,
            receivedAt: now
        )
        XCTAssertEqual(quote.open, 199)
        XCTAssertEqual(quote.volume, 12_345)
        XCTAssertNil(quote.high52w)
        XCTAssertEqual(quote.currencyCode, "USD")
        XCTAssertEqual(quote.observation?.source, .yahoo)
        XCTAssertEqual(
            try XCTUnwrap(quote.observation?.observedAt).timeIntervalSince1970,
            now.timeIntervalSince1970,
            accuracy: 0.001
        )
    }

    func testTencentFixtureKeepsHongKongVolumeInSharesAndOptionalFundamentalsNil() throws {
        var values = [String](repeating: "", count: 35)
        values[1] = "腾讯控股"
        values[3] = "550"
        values[4] = "545"
        values[5] = "548"
        values[6] = "1234"
        values[30] = "20260803100000"
        values[33] = "552"
        values[34] = "543"
        let quote = try XCTUnwrap(TencentQuoteSnapshotParser.quote(
            fields: TencentSnapshotFields(values: values),
            security: SecurityID(market: .hk, code: "00700"),
            receivedAt: Date()
        ))
        XCTAssertEqual(quote.volume, 1234)
        XCTAssertNil(quote.peRatio)
        XCTAssertEqual(quote.currencyCode, "HKD")
        XCTAssertEqual(quote.observation?.source, .tencent)
    }

    func testThreeProvidersRejectMalformedOrInvalidCoreSnapshots() {
        XCTAssertThrowsError(try EastmoneyProvider.parseDetailQuote(
            ["f58": "坏响应", "f43": "-"],
            security: SecurityID(market: .sh, code: "600000"),
            receivedAt: Date()
        )) { error in
            guard case DataSourceError.badResponse = error else {
                return XCTFail("Unexpected Eastmoney error: \(error)")
            }
        }

        XCTAssertThrowsError(try YahooFinanceProvider.parseChartQuote(
            ["chart": ["result": [["meta": ["regularMarketPrice": -1]]]]],
            security: SecurityID(market: .us, code: "AAPL"),
            receivedAt: Date()
        )) { error in
            guard case DataSourceError.badResponse = error else {
                return XCTFail("Unexpected Yahoo error: \(error)")
            }
        }

        var malformedTencent = [String](repeating: "", count: 35)
        malformedTencent[1] = "坏响应"
        malformedTencent[3] = "-"
        XCTAssertNil(TencentQuoteSnapshotParser.quote(
            fields: TencentSnapshotFields(values: malformedTencent),
            security: SecurityID(market: .hk, code: "00700"),
            receivedAt: Date()
        ))
    }
}

@MainActor
final class WatchlistPersistenceContractTests: XCTestCase {
    func testLegacyJSONImportsOnceNormalizesDuplicatesAndPreservesAnEmptyWatchlist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacyURL = directory.appendingPathComponent("portfolios.json")
        let legacy = [
            WatchlistStore.Entry(security: SecurityID(market: .hk, code: "700"), name: "Tencent"),
            WatchlistStore.Entry(security: SecurityID(market: .hk, code: "00700"), name: "腾讯控股"),
            WatchlistStore.Entry(security: SecurityID(market: .us, code: "aapl.oq"), name: "Apple"),
        ]
        let original = try JSONEncoder().encode(legacy)
        try original.write(to: legacyURL)
        let container = try WatchlistStore.makeInMemoryContainer()

        let imported = try WatchlistStore(
            container: container,
            legacyJSONURL: legacyURL,
            seedDefaultsWhenNoLegacy: false
        )
        XCTAssertEqual(imported.entries.map(\.security.id), ["hk.00700", "us.AAPL"])
        XCTAssertEqual(try Data(contentsOf: legacyURL), original)
        XCTAssertTrue(try XCTUnwrap(imported.legacyBackupURL).lastPathComponent.contains("backup"))

        imported.remove(atOffsets: IndexSet(integersIn: 0..<imported.entries.count))
        let relaunched = try WatchlistStore(
            container: container,
            legacyJSONURL: legacyURL,
            seedDefaultsWhenNoLegacy: false
        )
        XCTAssertTrue(relaunched.entries.isEmpty, "A user-cleared list must not be seeded or re-imported")
    }

    func testMalformedLegacyJSONRemainsUntouchedAndMigrationCanRetry() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacyURL = directory.appendingPathComponent("portfolios.json")
        let malformed = Data("not-json".utf8)
        try malformed.write(to: legacyURL)

        let store = try WatchlistStore(
            container: WatchlistStore.makeInMemoryContainer(),
            legacyJSONURL: legacyURL,
            seedDefaultsWhenNoLegacy: false
        )
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertNotNil(store.migrationIssue)
        XCTAssertNil(store.legacyBackupURL)
        XCTAssertEqual(try Data(contentsOf: legacyURL), malformed)
    }

    func testCacheMetadataPersistsInSwiftData() async throws {
        let store = try WatchlistStore(
            container: WatchlistStore.makeInMemoryContainer(),
            legacyJSONURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("missing-\(UUID().uuidString).json"),
            seedDefaultsWhenNoLegacy: false
        )
        let now = Date()
        store.recordCacheMetadata(
            key: "router.automatic|detail|hk.00700",
            providerRaw: MarketDataSource.tencent.rawValue,
            storedAt: now,
            expiresAt: now.addingTimeInterval(5)
        )
        XCTAssertEqual(store.cacheMetadataCount(), 1, store.persistenceIssue ?? "No persistence error")
    }
}

private actor CallCounter {
    private(set) var value = 0
    func increment() { value += 1 }
}

private actor CancellationProbe {
    private(set) var wasCancelled = false
    func markCancelled() { wasCancelled = true }
}

final class MarketRoutingContractTests: XCTestCase {
    private let security = SecurityID(market: .hk, code: "00700")

    func testAutomaticRouteRejectsInvalidPrimaryAndFallsBackWithoutMixingSnapshots() async throws {
        let primaryCalls = CallCounter()
        let fallbackCalls = CallCounter()
        let invalid = MarketSnapshotEndpoint(
            source: .tencent,
            supportedMarkets: Set(Market.allCases),
            detail: { security in
                await primaryCalls.increment()
                var quote = Quote(security: security, name: "invalid")
                quote.lastPrice = -1
                return (quote, OrderBook())
            },
            search: { _ in [] }
        )
        let valid = MarketSnapshotEndpoint(
            source: .yahoo,
            supportedMarkets: Set(Market.allCases),
            detail: { security in
                await fallbackCalls.increment()
                return (Self.quote(security, source: .yahoo), nil)
            },
            search: { _ in [] }
        )
        let router = MarketSnapshotRouter(
            endpoints: [.tencent: invalid, .yahoo: valid],
            mode: .automatic,
            policy: .init(attemptTimeout: 0.1, totalTimeout: 0.3, circuitFailureThreshold: 2)
        )

        let (quote, book) = try await router.quoteDetail(for: security)

        XCTAssertEqual(quote.observation?.source, .yahoo)
        XCTAssertNil(book, "Order book and quote must originate from one provider snapshot")
        let primaryCount = await primaryCalls.value
        let fallbackCount = await fallbackCalls.value
        XCTAssertEqual(primaryCount, 1)
        XCTAssertEqual(fallbackCount, 1)
    }

    func testManualSourceLockFailsExplicitlyWithoutCrossSourceFallback() async throws {
        let fallbackCalls = CallCounter()
        let locked = MarketSnapshotEndpoint(
            source: .tencent,
            supportedMarkets: [.sh, .sz],
            detail: { _ in throw DataSourceError.badResponse("should not run") },
            search: { _ in [] }
        )
        let fallback = MarketSnapshotEndpoint(
            source: .yahoo,
            supportedMarkets: Set(Market.allCases),
            detail: { security in
                await fallbackCalls.increment()
                return (Self.quote(security, source: .yahoo), nil)
            },
            search: { _ in [] }
        )
        let router = MarketSnapshotRouter(
            endpoints: [.tencent: locked, .yahoo: fallback],
            mode: .tencent,
            policy: .testing
        )

        do {
            _ = try await router.quoteDetail(for: security)
            XCTFail("A locked unsupported source must fail")
        } catch let error as DataSourceError {
            guard case .unsupported = error else { return XCTFail("Unexpected error: \(error)") }
        }
        let fallbackCount = await fallbackCalls.value
        XCTAssertEqual(fallbackCount, 0)
    }

    func testTimeoutStartsFallbackAndCircuitTemporarilySkipsRepeatedlyInvalidSource() async throws {
        let primaryCalls = CallCounter()
        let slowInvalid = MarketSnapshotEndpoint(
            source: .tencent,
            supportedMarkets: Set(Market.allCases),
            detail: { security in
                await primaryCalls.increment()
                try await Task.sleep(for: .milliseconds(500))
                var quote = Self.quote(security, source: .tencent)
                quote.lastPrice = -.infinity
                return (quote, nil)
            },
            search: { _ in [] }
        )
        let fallback = MarketSnapshotEndpoint(
            source: .yahoo,
            supportedMarkets: Set(Market.allCases),
            detail: { (Self.quote($0, source: .yahoo), nil) },
            search: { _ in [] }
        )
        let router = MarketSnapshotRouter(
            endpoints: [.tencent: slowInvalid, .yahoo: fallback],
            mode: .automatic,
            policy: .init(
                attemptTimeout: 0.03,
                totalTimeout: 0.45,
                circuitFailureThreshold: 2,
                circuitOpenDuration: 0.25
            )
        )

        let started = Date()
        _ = try await router.quoteDetail(for: security)
        _ = try await router.quoteDetail(for: security)
        _ = try await router.quoteDetail(for: security)
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.45)
        let callsWhileOpen = await primaryCalls.value
        XCTAssertEqual(callsWhileOpen, 2, "Open circuit must skip the unhealthy primary")

        try await Task.sleep(for: .milliseconds(300))
        _ = try await router.quoteDetail(for: security)
        let callsAfterCooldown = await primaryCalls.value
        XCTAssertEqual(callsAfterCooldown, 3, "Half-open circuit must probe after cooldown")
    }

    func testCancellationPreventsLateSnapshotDelivery() async throws {
        let endpoint = MarketSnapshotEndpoint(
            source: .tencent,
            supportedMarkets: Set(Market.allCases),
            detail: { security in
                try await Task.sleep(for: .seconds(1))
                return (Self.quote(security, source: .tencent), nil)
            },
            search: { _ in [] }
        )
        let router = MarketSnapshotRouter(
            endpoints: [.tencent: endpoint],
            mode: .tencent,
            policy: .init(attemptTimeout: 2, totalTimeout: 2)
        )
        let targetSecurity = security
        let request = Task { try await router.quoteDetail(for: targetSecurity) }
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("Cancelled request must not deliver a late quote")
        } catch is CancellationError {
            // expected
        }
    }

    func testConcurrentIdenticalRequestsShareOneFailureAndNegativeCache() async throws {
        let cache = ResponseCache()
        let calls = CallCounter()
        let operation: @Sendable () async throws -> Quote = {
            await calls.increment()
            try await Task.sleep(for: .milliseconds(20))
            throw DataSourceError.badResponse("offline")
        }

        async let first: Quote? = try? cache.fetch("same", ttl: 1, operation: operation)
        async let second: Quote? = try? cache.fetch("same", ttl: 1, operation: operation)
        _ = await (first, second)
        _ = try? await cache.fetch("same", ttl: 1, operation: operation) as Quote

        let callCount = await calls.value
        XCTAssertEqual(callCount, 1)
    }

    func testBatchBadSymbolIsIsolatedAndSearchDeduplicatesCanonicalSymbols() async throws {
        let endpoint = MarketSnapshotEndpoint(
            source: .yahoo,
            supportedMarkets: Set(Market.allCases),
            detail: { security in
                if security.code == "BAD" { throw DataSourceError.badResponse("bad symbol") }
                return (Self.quote(security, source: .yahoo), nil)
            },
            search: { _ in
                [
                    SearchResult(security: SecurityID(market: .hk, code: "700"), name: "腾讯", typeName: "港股"),
                    SearchResult(security: SecurityID(market: .hk, code: "00700"), name: "Tencent", typeName: "HK"),
                    SearchResult(security: SecurityID(market: .us, code: "AAPL.OQ"), name: "Apple", typeName: "US")
                ]
            }
        )
        let router = MarketSnapshotRouter(
            endpoints: [.yahoo: endpoint],
            mode: .automatic,
            policy: .testing
        )
        let good = SecurityID(market: .us, code: "AAPL")
        let bad = SecurityID(market: .us, code: "BAD")

        let quotes = try await router.quotes(for: [good, bad])
        let search = try await router.search(keyword: "tencent")

        XCTAssertEqual(quotes.map(\.security), [good])
        XCTAssertEqual(Set(search.map(\.security)), [SecurityID(market: .hk, code: "00700"), good])
    }

    func testStaleWhileRevalidateReturnsMarkedCacheBeforeBackgroundRefresh() async throws {
        let cache = ResponseCache()
        let initial = Self.quote(security, source: .tencent)
        _ = try await cache.fetch("quote", ttl: 0.01) { initial } as Quote
        try await Task.sleep(for: .milliseconds(20))
        let refreshed = Self.quote(security, source: .yahoo)

        let stale: Quote = try await cache.fetchStaleWhileRevalidate(
            "quote",
            ttl: 1,
            maxStale: 60,
            operation: {
                try await Task.sleep(for: .milliseconds(20))
                return refreshed
            },
            markStale: { value, offline in value.markedAsCache(offline: offline) }
        )
        XCTAssertEqual(stale.observation?.connectivity, .staleCache)
        XCTAssertEqual(stale.observation?.source, .tencent)

        try await Task.sleep(for: .milliseconds(40))
        let current: Quote = try await cache.fetch("quote", ttl: 1) { initial }
        XCTAssertEqual(current.observation?.source, .yahoo)
    }

    func testFailedBackgroundRefreshMarksSubsequentCacheAsOffline() async throws {
        let cache = ResponseCache()
        let initial = Self.quote(security, source: .tencent)
        _ = try await cache.fetch("offline", ttl: 0.01) { initial } as Quote
        try await Task.sleep(for: .milliseconds(20))
        let failing: @Sendable () async throws -> Quote = {
            throw DataSourceError.network(URLError(.notConnectedToInternet))
        }

        let first: Quote = try await cache.fetchStaleWhileRevalidate(
            "offline",
            ttl: 1,
            maxStale: 60,
            operation: failing,
            markStale: { value, offline in value.markedAsCache(offline: offline) }
        )
        XCTAssertEqual(first.observation?.connectivity, .staleCache)
        try await Task.sleep(for: .milliseconds(20))
        let offline: Quote = try await cache.fetchStaleWhileRevalidate(
            "offline",
            ttl: 1,
            maxStale: 60,
            operation: failing,
            markStale: { value, isOffline in value.markedAsCache(offline: isOffline) }
        )
        XCTAssertEqual(offline.observation?.connectivity, .offlineCache)
    }

    func testKnownOfflineStateMarksFirstStaleReadAndLastCancelledWaiterStopsNetworkTask() async throws {
        let offlineCache = ResponseCache(reportsOffline: { true })
        let initial = Self.quote(security, source: .tencent)
        _ = try await offlineCache.fetch("known-offline", ttl: 0.01) { initial } as Quote
        try await Task.sleep(for: .milliseconds(20))
        let cached: Quote = try await offlineCache.fetchStaleWhileRevalidate(
            "known-offline",
            ttl: 1,
            maxStale: 60,
            operation: { initial },
            markStale: { value, offline in value.markedAsCache(offline: offline) }
        )
        XCTAssertEqual(cached.observation?.connectivity, .offlineCache)

        let cache = ResponseCache(reportsOffline: { false })
        let probe = CancellationProbe()
        let request = Task {
            try await cache.fetch("cancel-network", ttl: 1) {
                try await withTaskCancellationHandler {
                    try await Task.sleep(for: .seconds(5))
                    return initial
                } onCancel: {
                    Task { await probe.markCancelled() }
                }
            } as Quote
        }
        try await Task.sleep(for: .milliseconds(20))
        request.cancel()
        _ = try? await request.value
        try await Task.sleep(for: .milliseconds(20))
        let operationWasCancelled = await probe.wasCancelled
        XCTAssertTrue(operationWasCancelled)
    }

    func testFailureBackoffTablesRemainCapacityBounded() async {
        let cache = ResponseCache(reportsOffline: { false })
        for index in 0..<300 {
            let result: Quote? = try? await cache.fetch("failure-\(index)", ttl: 1) {
                throw DataSourceError.badResponse("fixture")
            }
            XCTAssertNil(result)
        }
        let counts = await cache.diagnosticCounts()
        XCTAssertLessThanOrEqual(counts.failures, 256)
        XCTAssertLessThanOrEqual(counts.failureCounts, 256)
    }

    private static func quote(_ security: SecurityID, source: MarketDataSource) -> Quote {
        var quote = Quote(security: security, name: security.code)
        quote.lastPrice = 100
        quote.prevClose = 99
        quote.high = 101
        quote.low = 98
        quote.observation = SourceObservation.make(
            source: source,
            observedAt: Date(),
            receivedAt: Date(),
            delay: .bestEffort,
            market: security.market
        )
        return quote
    }
}
