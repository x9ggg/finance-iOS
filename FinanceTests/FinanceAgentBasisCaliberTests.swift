import XCTest
@testable import Finance

/// Ticket 04 owner tests: the Bridge-side feature-table owner
/// (`AgentBasisCaliber`) is the single authoritative definition of the
/// geometry-table truncation caliber and of the known-defect field
/// annotation. Behavior is unchanged — the owner mirrors frozen Core,
/// including its known defects, and these tests lock the mirrors in place.
final class FinanceAgentBasisCaliberTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    // MARK: - 截取口径（逐棒几何表）

    func testGeometryTruncationCaliberMirrorsTheCurrentUntruncatedPrompt() {
        let count = 120
        let frame = makeFrame(count: count)

        // Spec caliber: the model-facing geometry table truncates to the
        // shared structure window.
        XCTAssertEqual(AgentBasisCaliber.structureWindowBars, 40)

        // Known upstream defect mirror: Core's PromptAssembler omits the
        // limit, so the prompt currently carries the full window. The owner
        // must keep mirroring that actual behavior, byte-for-byte, until the
        // upstream fix lands (then promptGeometryRows is the single landing
        // point that moves both sides).
        let rows = AgentBasisCaliber.promptGeometryRows(for: frame)
        XCTAssertEqual(rows.count, count)
        XCTAssertEqual(rows.map(\.seq), KlineFeatures.computeKlineGeometryFeatures(frame).map(\.seq))
        // Newest-first rows: the frame's full window, seq 1 = latest closed bar.
        XCTAssertEqual(rows.map(\.seq), Array(1...count))
    }

    func testDisclosureGeometryRowsMirrorThePromptRows() {
        let frame = makeFrame(count: 53)
        XCTAssertEqual(
            AgentBasisCaliber.disclosureGeometryRows(for: frame).map(\.seq),
            AgentBasisCaliber.promptGeometryRows(for: frame).map(\.seq)
        )
        // A short window is already inside the spec caliber — no extra
        // truncation appears on either side.
        XCTAssertEqual(AgentBasisCaliber.disclosureGeometryRows(for: frame).count, 53)
    }

    func testModelKlineTableKeepsTheCoreFullWindowCaliber() {
        let snapshot = makeSnapshot(count: 30)
        XCTAssertEqual(
            AgentBasisCaliber.modelKlineTable(for: snapshot),
            KlineTableRenderer.renderKlineTable(snapshot.asKlineFrame())
        )
    }

    func testStructureWindowMatchesCorePromptLookback() {
        let frame = makeFrame(count: 60)
        // Core's prompt block computes with its default lookback; the owner
        // passes the shared window explicitly and must stay on the same
        // caliber as the model-facing block.
        XCTAssertEqual(
            AgentBasisCaliber.structureFeatures(for: frame).lookbackBars,
            MarketFeatures.computeSimpleMarketFeatures(frame).lookbackBars
        )
        XCTAssertEqual(AgentBasisCaliber.structureFeatures(for: frame).pullbackDepthAtr,
                       MarketFeatures.computeSimpleMarketFeatures(frame).pullbackDepthAtr)
    }

    // MARK: - 缺陷字段标注（自最近极点回撤）

    func testKnownDefectFieldAnnotationHasSingleAuthoritativeDefinition() {
        XCTAssertEqual(AgentBasisKnownDefectField.allCases, [.pullbackFromRecentExtreme])
        // The annotation is tied to the disclosure fact it governs, and the
        // row builder routes through that mapping (not through a parallel
        // literal at the construction site).
        XCTAssertEqual(
            AgentBasisKnownDefectField.pullbackFromRecentExtreme.factKind,
            .pullback
        )
        XCTAssertEqual(
            AgentBasisKnownDefectField.pullbackFromRecentExtreme.upstreamIssue,
            "FA_desktop#18"
        )
    }

    func testPullbackFactPassesCoreValuesThroughUnchangedAndFeedsTheDisclosure() throws {
        let snapshot = makeSnapshot(count: 60)
        let features = AgentBasisCaliber.structureFeatures(for: snapshot.asKlineFrame())

        let row = AgentBasisCaliber.pullbackFact(from: features)
        XCTAssertEqual(row.kind, .pullback)
        XCTAssertEqual(row.value, .pullback(depthAtr: features.pullbackDepthAtr, bars: features.pullbackBars))
        XCTAssertNil(row.signedValue)

        // The disclosure's structure block carries exactly the owner's row —
        // the field has no second construction site.
        let model = AgentBasisProjection.make(snapshot: snapshot, outcome: AnalysisOutcome(snapshot: snapshot))
        let disclosed = try XCTUnwrap(model.structure.first { $0.kind == .pullback })
        XCTAssertEqual(disclosed, row)
    }

    // MARK: - 单一属主结构门（architecture gate）

    func testTableCalibersHaveExactlyOneBridgeDefinition() throws {
        let ownerFile = "AgentBasisCaliber.swift"
        let bridgeFiles = try swiftFiles(in: repoRoot.appendingPathComponent("Finance/Agent/Bridge"))
        // Each Core entry point may be touched by exactly one Bridge file —
        // the owner. A second call site would be a second caliber.
        for token in coreTableEntryPoints {
            let hits = try bridgeFiles.filter { file in
                try String(contentsOf: file, encoding: .utf8).contains(token)
            }
            XCTAssertEqual(
                hits.map(\.lastPathComponent), [ownerFile],
                "\(token) must have exactly one Bridge call site: the owner"
            )
        }

        let viewFiles = try swiftFiles(in: repoRoot.appendingPathComponent("Finance/Agent/Views"))
        for token in coreTableEntryPoints {
            for file in viewFiles {
                let text = try String(contentsOf: file, encoding: .utf8)
                XCTAssertFalse(text.contains(token), "\(file.lastPathComponent) must not compute feature tables")
            }
        }

        // The known-defect annotation is defined once and consumed through
        // the owner's fact row, so the descriptor's name appears in no other
        // production file.
        let productionFiles = try swiftFiles(in: repoRoot.appendingPathComponent("Finance"))
        let descriptorHits = try productionFiles.filter { file in
            try String(contentsOf: file, encoding: .utf8).contains("AgentBasisKnownDefectField")
        }
        XCTAssertEqual(
            descriptorHits.map(\.lastPathComponent), [ownerFile],
            "the known-defect annotation must live only in the owner"
        )
    }

    // MARK: - Fixtures

    /// Core entry points that build the feature tables. One Bridge call
    /// site each — the owner — is what makes the caliber single-sourced.
    private let coreTableEntryPoints = [
        "computeKlineGeometryFeatures", "renderKlineTable", "computeSimpleMarketFeatures",
    ]

    private func makeFrame(count: Int) -> KlineFrame {
        let bars = (0..<count).map { index in
            let close = 100.0 + Double(count - index) * 0.2 + Double(index % 5) * 0.05
            return KlineBar(
                seq: index + 1,
                tsOpen: Double(1_700_000_000 - index * 86_400) * 1_000,
                open: close - 0.1,
                high: close + 0.4,
                low: close - 0.4,
                close: close,
                volume: 1_000,
                closed: true
            )
        }
        return KlineFrame(
            symbol: "CALIBER",
            timeframe: "1D",
            bars: bars,
            indicators: computeIndicators(bars: bars),
            snapshotTsLocalMs: 1_700_000_000_000
        )
    }

    private func makeSnapshot(count: Int) -> AnalysisSnapshot {
        let bars = (0..<count).map { index in
            let close = 100.0 + Double(count - index) * 0.2
            return KlineBar(
                seq: index + 1,
                tsOpen: Double(1_700_000_000 - index * 86_400) * 1_000,
                open: close - 0.1,
                high: close + 0.4,
                low: close - 0.4,
                close: close,
                volume: 1_000,
                closed: true
            )
        }
        let instrument = MarketInstrument(providerID: "fixture", exchangeOrVenue: "SSE", sourceSymbol: "600000")
        let series = MarketSeries(
            instrument: instrument,
            timeframe: "1D",
            session: MarketSessionDefaults.sessionRules(forExchange: "SSE"),
            priceAdjustmentPolicy: .forwardAdjusted,
            derivation: nil
        )
        let provenance = SnapshotProvenance.from(
            series: series,
            trustTier: .official,
            requestTimeUTC: Date(timeIntervalSince1970: 1_700_000_000)
        )
        return AnalysisSnapshot(
            series: series,
            closedBars: bars,
            provenance: provenance,
            k1OpenTimeUTCMs: bars[0].tsOpen
        )
    }

    private func swiftFiles(in directory: URL) throws -> [URL] {
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)!
        return enumerator
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
