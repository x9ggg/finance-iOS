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

    func testGeometryTruncationCaliberMirrorsThe40RowModelPrompt() throws {
        let count = 120
        var bars = makeFrame(count: count).bars
        // Set K41 to an oversized range so K40 is classified as `inside` only when
        // multi-bar geometry features are computed on the full 120-bar window before truncation.
        bars[39] = KlineBar(
            seq: 40,
            tsOpen: bars[39].tsOpen,
            open: 96.0,
            high: 105.0,
            low: 95.0,
            close: 104.0,
            volume: 1_000,
            closed: true
        )
        bars[40] = KlineBar(
            seq: 41,
            tsOpen: bars[40].tsOpen,
            open: 90.0,
            high: 120.0,
            low: 80.0,
            close: 110.0,
            volume: 1_000,
            closed: true
        )
        let frame = KlineFrame(
            symbol: "CALIBER",
            timeframe: "1D",
            bars: bars,
            indicators: computeIndicators(bars: bars),
            snapshotTsLocalMs: 1_700_000_000_000
        )

        XCTAssertEqual(AgentBasisCaliber.structureWindowBars, 40)

        let rows = AgentBasisCaliber.promptGeometryRows(for: frame)
        XCTAssertEqual(rows.count, AgentBasisCaliber.structureWindowBars)
        XCTAssertEqual(rows.map(\.seq), Array(1...AgentBasisCaliber.structureWindowBars))
        XCTAssertEqual(rows.last?.barType, "inside", "Full-window multi-bar context must be preserved before 40-row truncation")

        // Verify Core's PromptAssembler renders the exact same 40-row truncated geometry table.
        let assembler = PromptAssembler()
        var settings = AgentCoreSettings()
        settings.provider.baseURL = ProviderKind.openai.defaultBaseURL
        settings.provider.model = ProviderKind.openai.defaultModel
        let stage1 = assembler.buildStage1(frame: frame, settings: settings)
        let stage1User = try XCTUnwrap(stage1.last?.content)
        let expectedTable = KlineFeatures.renderKlineFeatureTable(frame, limit: AgentBasisCaliber.structureWindowBars)
        XCTAssertTrue(stage1User.contains(expectedTable))
        XCTAssertFalse(stage1User.contains("\n41   | inside"))
        XCTAssertTrue(stage1User.contains("\n120  | "), "Kline price table keeps the full 120-bar window")
    }

    func testDisclosureGeometryRowsMirrorThePromptRowsForLongAndShortWindows() {
        let longFrame = makeFrame(count: 53)
        XCTAssertEqual(
            AgentBasisCaliber.disclosureGeometryRows(for: longFrame).map(\.seq),
            AgentBasisCaliber.promptGeometryRows(for: longFrame).map(\.seq)
        )
        XCTAssertEqual(
            AgentBasisCaliber.disclosureGeometryRows(for: longFrame).count,
            AgentBasisCaliber.structureWindowBars
        )

        // A short window (< 40 bars) is already inside the structure window —
        // no extra truncation or misleading header count appears on either side.
        let shortFrame = makeFrame(count: 25)
        XCTAssertEqual(
            AgentBasisCaliber.disclosureGeometryRows(for: shortFrame).map(\.seq),
            Array(1...25)
        )
        XCTAssertTrue(
            KlineFeatures.renderKlineFeatureTable(shortFrame, limit: AgentBasisCaliber.structureWindowBars)
                .contains("（几何特征：最近 25 根已收盘 K 线；")
        )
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

    // MARK: - 缺陷字段清单与最近枢轴回撤口径

    func testKnownDefectFieldRegistryIsEmptyAfterUpstreamSync() {
        XCTAssertTrue(AgentBasisKnownDefectField.allCases.isEmpty)
    }

    func testStructurePullbackAnchorsOnNewestPivotInsteadOfOldestWindowEdge() throws {
        var bars = makeFrame(count: 40).bars
        for index in bars.indices {
            let seq = index + 1
            let price: Double
            switch seq {
            case 1...5:
                price = 124.0 + Double(seq - 1) * 1.0
            case 6:
                price = 130.0
            case 7...34:
                price = 125.0 - Double(seq - 7) * 1.8
            case 35:
                price = 70.0
            default:
                price = 75.0 + Double(seq - 36) * 2.0
            }
            bars[index].open = price
            bars[index].close = price
            bars[index].high = price + 1.0
            bars[index].low = price - 1.0
        }
        bars[1].high = 126.0
        bars[1].low = 123.0
        bars[0].high = 125.0
        bars[0].low = 123.0
        bars[0].open = 124.0
        bars[0].close = 124.0

        let frame = KlineFrame(
            symbol: "CALIBER",
            timeframe: "1D",
            bars: bars,
            indicators: computeIndicators(bars: bars),
            snapshotTsLocalMs: 1_700_000_000_000
        )
        let features = AgentBasisCaliber.structureFeatures(for: frame)
        XCTAssertEqual(features.swings.first?.seq, 6)
        XCTAssertEqual(features.pullbackBars, 5)
        XCTAssertGreaterThan(try XCTUnwrap(features.pullbackDepthAtr), 0)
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
