import XCTest
@testable import Finance

final class FinanceAgentBasisDisclosureTests: XCTestCase {
    func testDisclosureBuildsNativeSixteenColumnGeometryAndSignedChange() throws {
        let snapshot = try eligibleSnapshot()
        let outcome = AnalysisOutcome(
            stage1: .object([
                "gate_trace": .array([
                    .object([
                        "node_id": .string("2.1"),
                        "question": .string("趋势是否完好？"),
                        "answer": .string("是"),
                        "reason": .string("模型节点"),
                        "bar_range": .string("K8-K1"),
                    ]),
                    .object([
                        "node_id": .string("2.3"),
                        "question": .string("当前方向"),
                        "answer": .string("bearish"),
                        "reason": .string("程序投票"),
                        "bar_range": .string("K40-K1"),
                        "program_filled": .bool(true),
                    ]),
                ]),
            ]),
            stage2: .object([
                "decision_trace": .array([
                    .object([
                        "node_id": .string("10.3"),
                        "question": .string("是否满足入场？"),
                        "answer": .string("否"),
                        "reason": .string("等待结构"),
                        "bar_range": .string("K5-K1"),
                    ]),
                ]),
            ]),
            snapshot: snapshot
        )

        let model = AgentBasisProjection.make(snapshot: snapshot, outcome: outcome)

        XCTAssertEqual(model.geometry.columns.map(\.kind), AgentBasisProjection.geometryColumnKinds)
        XCTAssertEqual(model.geometry.columns.count, 16)
        XCTAssertEqual(
            model.geometry.rows.count,
            min(snapshot.closedBars.count, AgentBasisCaliber.structureWindowBars)
        )
        XCTAssertEqual(model.kline.rows.count, snapshot.closedBars.count)
        XCTAssertEqual(model.kline.rows.first?.count, model.kline.columns.count)
        XCTAssertEqual(model.geometry.rows.first?.count, 16)

        let changeIndex = try XCTUnwrap(model.kline.columns.firstIndex(where: { $0.id == "change" }))
        let changeCell = try XCTUnwrap(model.kline.rows.first?[changeIndex])
        let changeText = AgentBasisPresentation.cellText(changeCell, column: .change)
        XCTAssertTrue(changeText.contains("+") || changeText.contains("-"), changeText)
        XCTAssertTrue(changeText.hasSuffix("%"), changeText)
        XCTAssertNotNil(changeCell.signedValue)

        XCTAssertFalse(model.structure.isEmpty)
        XCTAssertEqual(model.programNodes.count, 3)
        XCTAssertTrue(model.programNodes.allSatisfy(\.isProgramFilled))
        XCTAssertEqual(Set(model.programNodes.map(\.nodeId)), Set(["1.1", "2.3", "2.4"]))
        XCTAssertFalse(model.programNodes.contains { $0.question.isEmpty || $0.answer.isEmpty || $0.reason.isEmpty || $0.barRange.isEmpty })

        XCTAssertEqual(model.stage1Trace.map(\.nodeId), ["2.1", "2.3"])
        XCTAssertEqual(model.stage1Trace.map(\.isProgramFilled), [false, true])
        XCTAssertEqual(model.stage2Trace.map(\.nodeId), ["10.3"])
        XCTAssertEqual(model.stage2Trace.first?.isProgramFilled, false)
        XCTAssertEqual(model.stage2Trace.first?.barRange, "K5-K1")
    }

    func testStage2FallsBackToGateTraceWhenDecisionTraceIsEmpty() throws {
        let snapshot = try eligibleSnapshot()
        let outcome = AnalysisOutcome(
            stage2: .object([
                "decision_trace": .array([]),
                "gate_trace": .array([
                    .object([
                        "node_id": .string("9.1"),
                        "question": .string("是否突破？"),
                        "answer": .string("否"),
                        "reason": .string("回退轨迹"),
                        "bar_range": .string("K3-K1"),
                    ]),
                ]),
            ]),
            snapshot: snapshot
        )
        let model = AgentBasisProjection.make(snapshot: snapshot, outcome: outcome)
        XCTAssertEqual(model.stage2Trace.map(\.nodeId), ["9.1"])
        XCTAssertEqual(model.stage2Trace.first?.reason, "回退轨迹")
    }

    func testSemanticIdentitiesLocalizeBasisTokensWithoutDisplayingMachineCodes() {
        let identities: [AgentBasisSemanticIdentity] = [
            .init(domain: .candleDirection, machineCode: "bull"),
            .init(domain: .barType, machineCode: "outside_bull"),
            .init(domain: .emaRelation, machineCode: "above"),
            .init(domain: .insideSequence, machineCode: "iii"),
            .init(domain: .microDouble, machineCode: "MDB"),
            .init(domain: .gap, machineCode: "bull_gap"),
            .init(domain: .breakoutDirection, machineCode: "both"),
            .init(domain: .followThrough, machineCode: "failed"),
            AgentBasisSemanticIdentity(domain: .zone, machineCode: "upper_third"),
            .init(domain: .swingStructure, machineCode: "HH+HL"),
            .init(domain: .pivotKind, machineCode: "high"),
            AgentBasisSemanticIdentity(domain: .breakoutLevel, machineCode: "range_high"),
            AgentBasisSemanticIdentity(domain: .breakoutEvent, machineCode: "breakout"),
            .init(domain: .hlCandidate, machineCode: "h3"),
            .init(domain: .measuredMove, machineCode: "leg_down"),
        ]
        let rendered = identities.map(AgentBasisPresentation.semanticText)
        XCTAssertEqual(rendered.count, 15)
        XCTAssertTrue(rendered.allSatisfy { !$0.isEmpty })
        for token in ["outside_bull", "bull_gap", "upper_third", "range_high", "leg_down"] {
            XCTAssertFalse(rendered.joined(separator: " ").contains(token))
        }
        let unknownZone = AgentBasisSemanticIdentity(domain: .zone, machineCode: "future_token")
        XCTAssertEqual(
            AgentBasisPresentation.semanticText(unknownZone, locale: Locale(identifier: "zh-Hans")),
            "未知"
        )
        XCTAssertEqual(
            AgentBasisPresentation.semanticText(unknownZone, locale: Locale(identifier: "en")),
            "Unknown"
        )
        XCTAssertEqual(
            AgentBasisPresentation.semanticText(unknownZone),
            AgentViewsSemanticLocalizer.localized("未知")
        )
        let trace = AgentBasisPresentation.humanized(
            "normal_channel / range_high / output_normalization"
        )
        XCTAssertFalse(trace.contains("normal_channel"))
        XCTAssertFalse(trace.contains("range_high"))
        XCTAssertFalse(trace.contains("output_normalization"))
    }

    func testNoPlanAndBasisViewsUseOnlyDynamicTypeSemanticFonts() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        for relative in [
            "Finance/Agent/Views/AgentNoPlanCard.swift",
            "Finance/Agent/Views/AgentBasisDisclosureView.swift",
        ] {
            let source = try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
            XCTAssertFalse(source.contains("DesignTypography.text(size:"), relative)
            XCTAssertFalse(source.contains("DesignTypography.number(size:"), relative)
            XCTAssertTrue(source.contains("DesignTypography.text(."), relative)
        }
    }

#if DEBUG
    func testUIFixtureSnapshotProducesWideGeometryRows() throws {
        let security = SecurityID(market: .sz, code: "000001")
        guard let loaded = AgentUITestFixtures.qualityOutcome(for: security),
              case .eligible(let snapshot, _, _, _) = loaded
        else {
            return XCTFail("expected eligible fixture snapshot")
        }
        let model = AgentBasisProjection.make(snapshot: snapshot, outcome: AnalysisOutcome(snapshot: snapshot))
        XCTAssertEqual(model.geometry.columns.count, 16)
        XCTAssertEqual(
            model.geometry.rows.count,
            min(snapshot.closedBars.count, AgentBasisCaliber.structureWindowBars)
        )
        XCTAssertGreaterThan(model.geometry.columns.map { AgentBasisPresentation.columnWidth($0.kind) }.reduce(0, +), 400)
        XCTAssertFalse(model.programNodes.isEmpty)
        XCTAssertTrue(model.stage2Trace.isEmpty)
    }
#endif

    private func eligibleSnapshot() throws -> AnalysisSnapshot {
        let security = SecurityID(market: .sz, code: "000001")
        let calendar = CompositeTradingCalendar()
        let window = try closedWindow(for: security, calendar: calendar)
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: security,
            dataSourceKind: .automatic,
            repositoryName: "basis-disclosure-repository",
            repositoryCacheIdentity: "basis-disclosure-repository"
        ).get()
        let outcome = RepositoryKlineQualityPipeline.evaluate(
            bars: window.bars,
            security: security,
            fetch: facts,
            now: window.now,
            calendar: calendar
        )
        guard case .eligible(let snapshot, _, _, _) = outcome else {
            XCTFail("expected eligible snapshot, got \(outcome)")
            throw SnapshotError.unexpected
        }
        return snapshot
    }

    private func closedWindow(
        for security: SecurityID,
        calendar: CompositeTradingCalendar,
        count: Int = RepositoryKlineMapping.requiredClosedBarCount
    ) throws -> (bars: [KLineBar], now: Date) {
        let dates = try tradingDates(for: security, calendar: calendar, count: count)
        let bars = dates.enumerated().map { index, date in
            KLineBar(
                date: date,
                open: 10 + Double(index) * 0.01,
                high: 10.8 + Double(index) * 0.01,
                low: 9.4 + Double(index) * 0.01,
                close: 10.3 + Double(index) * 0.01,
                volume: 1_000,
                amount: 10_000
            )
        }
        let last = try XCTUnwrap(dates.last)
        return (bars, last.addingTimeInterval(86_400 + 3_600))
    }

    private func tradingDates(
        for security: SecurityID,
        calendar: CompositeTradingCalendar,
        count: Int
    ) throws -> [Date] {
        let session = RepositoryKlineMapping.sessionRules(for: security.market)
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: security.market.exchangeTimeZone)
        let start = try XCTUnwrap(formatter.date(from: "2025-06-03"))
        var cursor = start.timeIntervalSince1970 * 1_000
        var dates = [start]
        while dates.count < count {
            let next = calendar.expectedNextOpenMs(
                afterOpenMs: cursor,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            )
            let nextMs = try XCTUnwrap(next)
            dates.append(Date(timeIntervalSince1970: nextMs / 1_000))
            cursor = nextMs
        }
        return dates
    }

    private enum SnapshotError: Error { case unexpected }
}
