import XCTest
@testable import Finance

@MainActor
final class FinanceAgentHistoryAndRetentionTests: XCTestCase {
    private let shenzhen = SecurityID(market: .sz, code: "000001")
    private let shanghai = SecurityID(market: .sh, code: "600000")
    private let hongKong = SecurityID(market: .hk, code: "00700")
    private let calendar = CompositeTradingCalendar()
    private nonisolated(unsafe) var traceDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinanceAgentHistoryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        traceDirectory = root
    }

    override func tearDownWithError() throws {
        MainActor.assumeIsolated {
            AgentSessionRetentionStore.shared.clearAll()
        }
        if let traceDirectory {
            try? FileManager.default.removeItem(at: traceDirectory)
        }
        try super.tearDownWithError()
    }

    func testRetentionStoreRestoresSealedSessionAndFollowUpTurnsWithoutRecomputing() async throws {
        let store = AgentSessionRetentionStore(maxRetainedCount: 4)
        let snapshot = try makeSnapshot(for: shenzhen)
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2PlanJSON()),
            AgentScriptedLLMReply(content: "突破回踩区间上沿确认有效。"),
        ])
        let settings = makeCoreSettings()
        let session = makePageSession(security: shenzhen, snapshot: snapshot, client: client, settings: settings)

        await session.start()
        XCTAssertTrue(store.canRetain(session))
        XCTAssertEqual(client.callCount, 2)

        session.sendFollowUp("方向依据是什么？")
        for _ in 0..<80 {
            if session.followUpTurns.first?.assistantText == "突破回踩区间上沿确认有效。",
               !session.isFollowUpStreaming {
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(session.followUpTurns.count, 1)
        XCTAssertEqual(session.followUpTurns.first?.assistantText, "突破回踩区间上沿确认有效。")

        store.park(session, providerKind: .deepseek, settings: settings)
        let restored = try XCTUnwrap(
            store.retainedSession(for: shenzhen, providerKind: .deepseek, matching: settings)
        )
        XCTAssertTrue(restored === session)
        XCTAssertEqual(restored.followUpTurns.count, 1)
        XCTAssertEqual(client.callCount, 3, "Restoring a parked session must not trigger any new model calls")
    }

    func testRetentionStoreInvalidatesOnSettingsChangeRejectsFailedRunsAndEvictsLRU() async throws {
        let store = AgentSessionRetentionStore(maxRetainedCount: 2)
        let settings = makeCoreSettings()

        let failedClient = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(error: .transport("offline")),
        ])
        let failedSession = makePageSession(
            security: shenzhen,
            snapshot: try makeSnapshot(for: shenzhen),
            client: failedClient,
            settings: settings
        )
        await failedSession.start()
        XCTAssertFalse(store.canRetain(failedSession))
        store.park(failedSession, providerKind: .deepseek, settings: settings)
        XCTAssertNil(store.retainedSession(for: shenzhen, providerKind: .deepseek, matching: settings))

        for (offset, sec) in [shenzhen, shanghai, hongKong].enumerated() {
            let client = AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON()),
                AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            ])
            let s = makePageSession(security: sec, snapshot: try makeSnapshot(for: sec), client: client, settings: settings)
            await s.start()
            store.park(
                s,
                providerKind: .deepseek,
                settings: settings,
                now: Date(timeIntervalSince1970: Double(1_700_000_000 + offset * 60))
            )
        }
        XCTAssertEqual(store.retainedCount, 2)
        XCTAssertNil(
            store.retainedSession(for: shenzhen, providerKind: .deepseek, matching: settings),
            "Oldest parked security must be evicted when maxRetainedCount is exceeded"
        )
        XCTAssertNotNil(store.retainedSession(for: shanghai, providerKind: .deepseek, matching: settings))

        var updatedStance = settings
        updatedStance.general.decisionStance = .aggressive
        XCTAssertNil(
            store.retainedSession(for: shanghai, providerKind: .deepseek, matching: updatedStance),
            "Changing decision stance must invalidate retained diagnosis"
        )
    }

    func testUserCacheClearEvictsSharedRetainedSessions() async throws {
        let settings = makeCoreSettings()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = makePageSession(
            security: shenzhen,
            snapshot: try makeSnapshot(for: shenzhen),
            client: client,
            settings: settings
        )
        await session.start()
        AgentSessionRetentionStore.shared.park(session, providerKind: .deepseek, settings: settings)
        XCTAssertEqual(AgentSessionRetentionStore.shared.retainedCount, 1)

        await AgentCacheMaintenance.clearUserCaches()
        XCTAssertEqual(AgentSessionRetentionStore.shared.retainedCount, 0)
    }

    func testTraceHistoryLoaderReadsDurableTracesSkipsCorruptFilesAndPreservesNilPriceAbsence() async throws {
        let szSnapshot = try makeSnapshot(for: shenzhen, latestClose: 12.50)
        let hkSnapshot = try makeSnapshot(for: hongKong, latestClose: 380.00)
        let settings = makeCoreSettings()

        let planOrchestrator = TwoStageOrchestrator(
            client: AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON()),
                AgentScriptedLLMReply(content: validStage2PlanJSON()),
            ]),
            traceDirectory: traceDirectory
        )
        _ = await planOrchestrator.submit(
            snapshot: szSnapshot,
            settings: settings,
            cancel: CancelToken(),
            callbacks: StreamCallbacks()
        )

        let noPlanOrchestrator = TwoStageOrchestrator(
            client: AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON()),
                AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            ]),
            traceDirectory: traceDirectory
        )
        _ = await noPlanOrchestrator.submit(
            snapshot: hkSnapshot,
            settings: settings,
            cancel: CancelToken(),
            callbacks: StreamCallbacks()
        )

        // Foreign / corrupted JSON files in the directory must be ignored cleanly.
        try Data("{not-json".utf8).write(to: traceDirectory.appendingPathComponent("broken.json"))
        try Data(#"{"trace_schema_version":"analysis-trace-v1","integrity":{"algorithm":"SHA-256","content_sha256":"short"}}"#.utf8)
            .write(to: traceDirectory.appendingPathComponent("tampered.json"))

        let allRecords = AgentTraceHistoryLoader.loadRecords(in: traceDirectory)
        XCTAssertEqual(allRecords.count, 2)

        let szRecords = AgentTraceHistoryLoader.loadRecords(in: traceDirectory, filterSecurity: shenzhen)
        XCTAssertEqual(szRecords.count, 1)
        let szRecord = try XCTUnwrap(szRecords.first)
        XCTAssertEqual(szRecord.security, shenzhen)
        XCTAssertEqual(try XCTUnwrap(szRecord.snapshotClose), 12.50, accuracy: 1e-6)
        XCTAssertEqual(szRecord.diagnosis?.direction, .bullish)
        if case .referencePlan(let plan) = szRecord.planSummary {
            XCTAssertEqual(plan.direction, .long)
            XCTAssertEqual(plan.orderType, .breakout)
            XCTAssertGreaterThan(plan.entry, 0)
        } else {
            XCTFail("Expected referencePlan summary, got \(szRecord.planSummary)")
        }

        let hkRecord = try XCTUnwrap(AgentTraceHistoryLoader.loadRecords(in: traceDirectory, filterSecurity: hongKong).first)
        XCTAssertEqual(hkRecord.planSummary, .noPlan)

        // Post-hoc comparison & Repository spot lookup: never invent 0 when market data is absent.
        let present = AgentTracePostHocComparison.evaluate(snapshotClose: 12.50, latestPrice: 13.75)
        XCTAssertEqual(try XCTUnwrap(present.changePercent), 10.0, accuracy: 1e-6)

        let missingLatest = AgentTracePostHocComparison.evaluate(snapshotClose: 12.50, latestPrice: nil)
        XCTAssertNil(missingLatest.latestPrice)
        XCTAssertNil(missingLatest.changePercent)
        XCTAssertEqual(Format.price(missingLatest.latestPrice, market: .sz), "--")
        XCTAssertEqual(Format.percent(missingLatest.changePercent), "--")

        let zeroLatest = AgentTracePostHocComparison.evaluate(snapshotClose: 12.50, latestPrice: 0)
        XCTAssertNil(zeroLatest.latestPrice)
        XCTAssertNil(zeroLatest.changePercent)

        let stubRepo = StubQuoteRepository(quotes: [
            Quote(
                security: shenzhen, name: "平安银行",
                lastPrice: 13.75, prevClose: 12.50, open: 12.60, high: 13.80, low: 12.55,
                volume: 1_000
            ),
            Quote(
                security: hongKong, name: "腾讯控股",
                lastPrice: 0
            ),
        ])
        let prices = await AgentSnapshotLoader.latestReferencePrices(
            for: [shenzhen, hongKong, shanghai],
            repository: stubRepo
        )
        XCTAssertEqual(prices[shenzhen], 13.75)
        XCTAssertNil(prices[hongKong], "Zero placeholder quote must be dropped rather than treated as 0")
        XCTAssertNil(prices[shanghai], "Absent quote must remain nil")

        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        XCTAssertEqual(AgentHistoryPresentation.planBadge(szRecord.planSummary, locale: zh), "做多 · 突破单")
        XCTAssertEqual(AgentHistoryPresentation.planBadge(szRecord.planSummary, locale: en), "Long · Breakout order")
        XCTAssertEqual(AgentHistoryPresentation.planBadge(.noPlan, locale: en), "No reference plan")

        // Read-only detail projection must preserve Stage-2 structured rationale & provenance without network calls.
        XCTAssertFalse(szRecord.providerID.isEmpty)
        let szDetail = try XCTUnwrap(szRecord.resultModel)
        XCTAssertEqual(szDetail.direction, .long)
        XCTAssertEqual(szDetail.orderType, .breakout)
        XCTAssertFalse(szDetail.prices.isEmpty)
        XCTAssertNotNil(szDetail.reasoning)
        XCTAssertFalse(szDetail.keyFactors.isEmpty)

        // Single-record deletion must remove only the matching sealed trace and leave siblings & foreign files intact.
        XCTAssertFalse(
            AgentTraceHistoryLoader.deleteRecord(runID: AnalysisRunID("nonexistent-run"), in: traceDirectory)
        )
        XCTAssertTrue(
            AgentTraceHistoryLoader.deleteRecord(runID: szRecord.runID, in: traceDirectory)
        )
        let remaining = AgentTraceHistoryLoader.loadRecords(in: traceDirectory)
        XCTAssertEqual(remaining.map(\.runID), [hkRecord.runID])
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: traceDirectory.appendingPathComponent("broken.json").path),
            "Foreign non-trace files must never be deleted by deleteRecord(runID:)"
        )
    }

    // MARK: - Fixtures

    private struct StubQuoteRepository: MarketDataProvider {
        let name = "stub-quote-repo"
        let cacheIdentity = "stub-quote-repo"
        let quotes: [Quote]

        func quotes(for securities: [SecurityID]) async throws -> [Quote] { quotes }
        func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
            throw DataSourceError.unsupported(capability: "detail", provider: name)
        }
        func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
            throw DataSourceError.unsupported(capability: "minute", provider: name)
        }
        func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
            throw DataSourceError.unsupported(capability: "kline", provider: name)
        }
        func tickTrades(for security: SecurityID) async throws -> [TickTrade] { [] }
        func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] { [] }
        func boards(kind: BoardKind) async throws -> [BoardItem] { [] }
        func boardStocks(boardCode: String, count: Int) async throws -> [Quote] { [] }
        func search(keyword: String) async throws -> [SearchResult] { [] }
        func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] { [] }
        func profile(for security: SecurityID) async throws -> StockProfile {
            throw DataSourceError.unsupported(capability: "profile", provider: name)
        }
        func ipoCalendar() async throws -> [IPOItem] { [] }
        func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] { [] }
    }

    private func makeCoreSettings() -> AgentCoreSettings {
        var settings = AgentCoreSettings()
        settings.provider.model = "deepseek-chat"
        settings.provider.baseURL = "https://api.deepseek.com"
        settings.provider.apiKey = ""
        return settings
    }

    private func makePageSession(
        security: SecurityID,
        snapshot: AnalysisSnapshot,
        client: any LLMStreamingClient,
        settings: AgentCoreSettings
    ) -> AgentAnalysisPageSession {
        AgentAnalysisPageSession(
            security: security,
            dependencies: .init(
                load: {
                    .eligible(
                        snapshot: snapshot,
                        closedBarCount: snapshot.closedBars.count,
                        diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                    )
                },
                makeClient: { client },
                coreSettings: { settings },
                providerKind: { .deepseek },
                hasCredential: { true },
                followUpSessionFactory: AgentFollowUpSessionFactory { _, _ in client },
                traceDirectory: traceDirectory
            )
        )
    }

    private func makeSnapshot(for security: SecurityID, latestClose: Double = 12.50) throws -> AnalysisSnapshot {
        let dates = try tradingDates(for: security, count: 60)
        var repoBars: [KLineBar] = []
        for (idx, date) in dates.enumerated() {
            let isLast = idx == dates.count - 1
            let close = isLast ? latestClose : 11.0 + Double(idx) * 0.02
            repoBars.append(KLineBar(
                date: date,
                open: close - 0.1,
                high: close + 0.2,
                low: close - 0.2,
                close: close,
                volume: 100_000,
                amount: nil
            ))
        }
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: security,
            dataSourceKind: .automatic,
            repositoryName: "history-test-repo",
            repositoryCacheIdentity: "history-test-repo"
        ).get()
        let outcome = RepositoryKlineQualityPipeline.evaluate(
            bars: repoBars,
            security: security,
            fetch: facts,
            now: Date(timeIntervalSince1970: 1_900_000_000),
            calendar: calendar
        )
        guard case .eligible(let snapshot, _, _, _) = outcome else {
            throw NSError(domain: "HistoryTest", code: 1)
        }
        return snapshot
    }

    private func tradingDates(for security: SecurityID, count: Int) throws -> [Date] {
        let session = RepositoryKlineMapping.sessionRules(for: security.market)
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: security.market.exchangeTimeZone)
        let start = try XCTUnwrap(formatter.date(from: "2025-06-03"))
        var cursor = start.timeIntervalSince1970 * 1_000
        var dates = [start]
        while dates.count < count {
            let nextMs = try XCTUnwrap(calendar.expectedNextOpenMs(
                afterOpenMs: cursor,
                timeframe: RepositoryKlineMapping.timeframe,
                sessionKey: session.sessionKey
            ))
            dates.append(Date(timeIntervalSince1970: nextMs / 1_000))
            cursor = nextMs
        }
        return dates
    }

    private func validStage1JSON() -> String {
        compactJSON([
            "cycle_position": "normal_channel",
            "direction": "bullish",
            "diagnosis_confidence": 0.65,
            "market_phase": "trending",
            "detected_patterns": [] as [String],
            "key_signals": ["ema_slope"],
            "htf_context": "日线",
            "entry_setup": "等待",
            "strategy_files_needed": [] as [String],
            "bar_by_bar_summary": [[
                "bar": "K1",
                "role": "structure",
                "bar_type": "other",
                "context_effect": "neutral",
                "follow_through": "pending",
                "trapped_side": "unknown",
                "reason": "fixture",
            ]],
            "gate_trace": [] as [Any],
            "gate_result": "proceed",
        ])
    }

    private func validStage2PlanJSON() -> String {
        compactJSON([
            "decision": [
                "order_type": "突破单",
                "order_direction": "做多",
                "entry_basis_bar": "K1",
                "entry_basis_extreme": "high",
                "entry_price": 12.80,
                "stop_loss_price": 12.10,
                "take_profit_price": 14.20,
                "reasoning": "突破最近高点。",
                "diagnosis_confidence": 0.65,
                "diagnosis_confidence_reasoning": "通道完好。",
                "trade_confidence": 0.55,
                "trade_confidence_reasoning": "顺势突破。",
                "key_factors": ["高点"],
                "watch_points": ["失效"],
                "risk_assessment": "跌破K1低点止损",
            ],
            "diagnosis_summary": [
                "cycle_position": "normal_channel",
                "direction": "bullish",
            ],
            "decision_trace": [] as [Any],
            "terminal": [
                "outcome": "trade",
                "node_id": "10.3",
                "label": "突破",
            ],
            "next_bar_prediction": [
                "unpredictable": true,
                "reasoning": "已关闭",
                "features_used": ["stage1_diagnosis"],
            ],
            "next_cycle_prediction": [
                "unpredictable": true,
                "reasoning": "已关闭",
                "features_used": ["stage1_diagnosis"],
            ],
        ])
    }

    private func validStage2NoOrderJSON() -> String {
        compactJSON([
            "decision": [
                "order_type": "不下单",
                "reasoning": "等待更清晰的结构。",
                "diagnosis_confidence": 0.55,
                "diagnosis_confidence_reasoning": "通道未破坏。",
                "trade_confidence": 0,
                "trade_confidence_reasoning": "不下单。",
                "key_factors": ["结构"],
                "watch_points": ["突破"],
                "risk_assessment": "观望",
            ],
            "diagnosis_summary": [
                "cycle_position": "normal_channel",
                "direction": "bullish",
            ],
            "decision_trace": [] as [Any],
            "terminal": [
                "outcome": "wait",
                "node_id": "10.3",
                "label": "不下单",
            ],
            "next_bar_prediction": [
                "unpredictable": true,
                "reasoning": "已关闭",
                "features_used": ["stage1_diagnosis"],
            ],
            "next_cycle_prediction": [
                "unpredictable": true,
                "reasoning": "已关闭",
                "features_used": ["stage1_diagnosis"],
            ],
        ])
    }

    private func compactJSON(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [])
        return String(data: data, encoding: .utf8)!
    }
}
