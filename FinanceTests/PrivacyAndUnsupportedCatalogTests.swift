import XCTest
@testable import Finance

// MARK: - Seams under test (Ticket 09)
// 1. UnsupportedCapabilityCatalog — public unsupported-feature registry
// 2. PrivacyRedactor / SensitiveContentPolicy — redaction and forbidden content
// 3. DiagnosticReportBuilder — exportable summary shape without secrets
// 4. ResponseCache.clearAll — user-facing cache wipe
// 5. HTTPClient transport policy — HTTPS-only request construction

final class UnsupportedCapabilityCatalogTests: XCTestCase {
    func testCatalogCoversRequiredUnsupportedDomainsWithConcreteFields() {
        let catalog = UnsupportedCapabilityCatalog.all
        XCTAssertFalse(catalog.isEmpty)

        let requiredCategories: Set<UnsupportedCapabilityCategory> = [
            .level2Depth,
            .optionsFutures,
            .specialSecurities,
            .proprietaryIndicators,
            .platformContent,
            .realtimePush,
        ]
        XCTAssertEqual(
            requiredCategories.subtracting(Set(catalog.map(\.category))),
            [],
            "Catalog must retain discoverable entries for every unsupported domain"
        )

        for entry in catalog {
            XCTAssertFalse(entry.id.isEmpty)
            XCTAssertFalse(entry.capabilityLabels.isEmpty, entry.id)
            XCTAssertFalse(entry.purpose.isEmpty, entry.id)
            XCTAssertFalse(entry.requiredFields.isEmpty, entry.id)
            XCTAssertFalse(entry.missingFields.isEmpty, entry.id)
            XCTAssertFalse(entry.reason.isEmpty, entry.id)
            XCTAssertFalse(entry.possibleAlternatives.isEmpty, entry.id)
            XCTAssertFalse(
                SensitiveContentPolicy.containsSensitiveContent(entry.documentationText),
                "Unsupported entry must not embed sensitive connection material: \(entry.id)"
            )
        }

        XCTAssertTrue(catalog.contains { $0.category == .level2Depth && $0.capabilityLabels.contains(where: { $0.contains("深度") || $0.contains("千档") }) })
        XCTAssertTrue(catalog.contains { $0.capabilityLabels.contains(where: { $0.contains("期权") }) })
        XCTAssertTrue(catalog.contains { $0.capabilityLabels.contains(where: { $0.contains("期货") }) })
        XCTAssertTrue(catalog.contains { $0.capabilityLabels.contains(where: { $0.contains("路演") }) })
        XCTAssertTrue(catalog.contains { $0.capabilityLabels.contains(where: { $0.contains("CDR") || $0.contains("跨市场") }) })
    }

    func testCatalogIsConsistentWithDocumentedUnsupportedInventory() throws {
        let docsRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("docs")
        let dataSources = try String(contentsOf: docsRoot.appendingPathComponent("DATA_SOURCES.md"), encoding: .utf8)
        let matrix = try String(contentsOf: docsRoot.appendingPathComponent("CAPABILITY_MATRIX.md"), encoding: .utf8)

        for marker in ["Level-2", "期权", "期货", "沪伦通", "路演", "无源"] {
            XCTAssertTrue(dataSources.contains(marker) || matrix.contains(marker), "Docs missing \(marker)")
        }

        XCTAssertTrue(matrix.contains("无源"))
    }
}

final class PrivacyRedactionTests: XCTestCase {
    func testRedactorScrubsURLsSymbolsBodiesAndDeviceIdentifiers() {
        let raw = """
        GET https://secret.example.com/v1/quote?token=abc&symbol=sh600000
        Authorization: Bearer super-secret
        Cookie: sid=device-xyz
        symbols=["sh.600000","hk.00700","AAPL"]
        body={"last":10.25,"prev":10.00}
        device=IDFA-1234-5678
        """
        let redacted = PrivacyRedactor.redact(raw)
        XCTAssertFalse(redacted.contains("https://"))
        XCTAssertFalse(redacted.contains("secret.example.com"))
        XCTAssertFalse(redacted.contains("super-secret"))
        XCTAssertFalse(redacted.contains("sh600000"))
        XCTAssertFalse(redacted.contains("IDFA-1234-5678"))
        XCTAssertTrue(redacted.contains("<redacted-url>") || redacted.lowercased().contains("redacted"))
        XCTAssertFalse(SensitiveContentPolicy.containsSensitiveContent(redacted))
    }

    func testSensitivePolicyFlagsFullEndpointsAndCredentials() {
        XCTAssertTrue(SensitiveContentPolicy.containsSensitiveContent("https://qt.gtimg.cn/q=sh600000"))
        XCTAssertTrue(SensitiveContentPolicy.containsSensitiveContent("Authorization: Bearer abc"))
        XCTAssertTrue(SensitiveContentPolicy.containsSensitiveContent("internal.service.host"))
        XCTAssertFalse(SensitiveContentPolicy.containsSensitiveContent("腾讯财经公开网页数据，尽力实时"))
        XCTAssertFalse(SensitiveContentPolicy.containsSensitiveContent("eastmoney.com 子域"))
    }

    func testRepositoryDocsFixturesAndCatalogAvoidSensitivePayloads() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paths = [
            root.appendingPathComponent("docs/CAPABILITY_MATRIX.md"),
            root.appendingPathComponent("docs/DATA_SOURCES.md"),
            root.appendingPathComponent("docs/PRIVACY.md"),
            root.appendingPathComponent("FinanceTests/Fixtures/tencent-a-share-quote.txt"),
        ]
        for path in paths {
            let text = try String(contentsOf: path, encoding: .utf8)
            XCTAssertFalse(
                SensitiveContentPolicy.containsSensitiveContent(text),
                "Sensitive content leaked in \(path.lastPathComponent)"
            )
        }
    }
}

final class DiagnosticExportTests: XCTestCase {
    func testDiagnosticReportContainsOnlySafeSummaryFields() async {
        await DiagnosticEventStore.shared.resetForTests()
        await DiagnosticEventStore.shared.record(provider: "腾讯财经", category: .timeout)
        await DiagnosticEventStore.shared.record(provider: "东方财富", category: .parse)
        await DiagnosticEventStore.shared.record(provider: "Yahoo Finance", category: .network)

        let report = await DiagnosticReportBuilder.make(
            appVersion: "1.0",
            buildNumber: "42",
            dataSourceMode: "automatic",
            cacheEntries: 3,
            cacheFailures: 1,
            generatedAt: Date(timeIntervalSince1970: 1_775_200_000)
        )

        let text = report.redactedText()
        XCTAssertTrue(text.contains("1.0"))
        XCTAssertTrue(text.contains("42"))
        XCTAssertTrue(text.contains("automatic"))
        XCTAssertTrue(text.contains("timeout") || text.contains("超时"))
        XCTAssertTrue(text.contains("parse") || text.contains("解析"))
        XCTAssertTrue(text.contains("network") || text.contains("网络"))
        XCTAssertFalse(text.contains("https://"))
        XCTAssertFalse(text.contains("sh.600000"))
        XCTAssertFalse(text.contains("Authorization"))
        XCTAssertFalse(SensitiveContentPolicy.containsSensitiveContent(text))
        XCTAssertEqual(report.cacheEntries, 3)
        XCTAssertEqual(report.cacheFailures, 1)
    }

    func testClearingCacheResetsDiagnosticCounts() async {
        let cache = ResponseCache(reportsOffline: { false })
        _ = try? await cache.fetch("privacy-test-key", ttl: 60) { "value" as String }
        var counts = await cache.diagnosticCounts()
        XCTAssertEqual(counts.entries, 1)

        await cache.clearAll()
        counts = await cache.diagnosticCounts()
        XCTAssertEqual(counts.entries, 0)
        XCTAssertEqual(counts.failures, 0)
        XCTAssertEqual(counts.failureCounts, 0)
    }
}

final class TransportPrivacyTests: XCTestCase {
    func testHTTPClientRejectsNonHTTPSURLs() async {
        do {
            _ = try await HTTPClient.get("http://example.com/quote")
            XCTFail("HTTP must be rejected")
        } catch let error as DataSourceError {
            let message = error.localizedDescription.lowercased()
            XCTAssertTrue(message.contains("https") || message.contains("非法"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testInfoPlistHasNoATSExceptions() throws {
        let infoURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Finance/Resources/Info.plist")
        let data = try Data(contentsOf: infoURL)
        let object = try PropertyListSerialization.propertyList(from: data, format: nil)
        let plist = try XCTUnwrap(object as? [String: Any])
        XCTAssertNil(plist["NSAppTransportSecurity"], "Global ATS exceptions are forbidden")
    }
}
