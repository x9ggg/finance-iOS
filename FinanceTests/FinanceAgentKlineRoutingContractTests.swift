import XCTest
import os
@testable import Finance

final class FinanceAgentKlineRoutingContractTests: XCTestCase {
    private let shenzhen = SecurityID(market: .sz, code: "000001")
    private let calendar = CompositeTradingCalendar()
    private var traceDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        traceDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fa02-routing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: traceDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let traceDirectory {
            try? FileManager.default.removeItem(at: traceDirectory)
        }
        try super.tearDownWithError()
    }

    @MainActor
    func testEmptyQualityLoadIsTechnicalFailureWithoutNoPlanCard() async throws {
        let loaded = try emptyLoad()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let constructed = CallCounter()
        let core = coreSettings()
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: { loaded },
            makeClient: {
                constructed.count += 1
                return client
            },
            coreSettings: { core },
            providerKind: { .deepseek },
            hasCredential: { true },
            traceDirectory: traceDirectory
        ))
        await session.start()

        XCTAssertEqual(constructed.count, 0)
        XCTAssertEqual(client.callCount, 0)
        let failure = session.activeFailure
        XCTAssertEqual(failure?.category, .unavailableData)
        XCTAssertEqual(failure?.reason, .noUsableBars)
        XCTAssertEqual(failure?.recovery, .some(.none))
        // Data-quality blocks stay in the failure pipeline; an empty outcome
        // has no conclusion at all, let alone a No-Plan card.
        XCTAssertNil(
            AgentOutcomeProjection.conclusion(of: .finished(closedBarCount: 0, outcome: AnalysisOutcome()))
        )
        XCTAssertEqual(session.progress.status(for: .dailyKline).state, .failed)
        XCTAssertEqual(session.progress.status(for: .stage1).state, .skipped)
        XCTAssertEqual(session.progress.status(for: .stage2).state, .skipped)
    }

    @MainActor
    func testContinuityGapWithAtLeast20BarsConstructsClientAndEntersStage1() async throws {
        var window = try closedWindow(closedCount: RepositoryKlineMapping.requiredClosedBarCount + 1)
        window.bars.remove(at: window.bars.count - 8)
        let quality = evaluate(bars: window.bars, now: window.now)
        guard case .eligible(let snapshot, _, _, let diagnostics) = quality else {
            return XCTFail("continuity gap with 20+ bars must remain eligible, got \(quality)")
        }
        XCTAssertTrue(diagnostics.contains(.continuityGap))
        XCTAssertFalse(diagnostics.isBlocking(.continuityGap))
        XCTAssertTrue(diagnostics.entersModelStages)
        XCTAssertTrue(diagnostics.continuationExplanation.contains("已基于现有数据继续分析"))

        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = await runSession(
            snapshot: snapshot,
            diagnostics: diagnostics,
            client: client,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 1)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertNotNil(session.outcome)
        // A non-blocking continuity gap must not be re-surfaced as a No-Plan
        // card: the run reaches a badged model conclusion instead.
        XCTAssertEqual(session.conclusion?.isBadged, true)
        XCTAssertTrue(session.progress.diagnostics.contains(.continuityGap))
        XCTAssertEqual(session.progress.status(for: .stage1).state, .completed)
    }

    @MainActor
    func testRecoveredOutOfOrderBarsWithAtLeast20ContinueThroughBothStages() async throws {
        var window = try closedWindow(closedCount: 40)
        let last = window.bars.removeLast()
        let previous = window.bars.removeLast()
        window.bars.append(last)
        window.bars.append(previous)

        let quality = evaluate(bars: window.bars, now: window.now)
        guard case .eligible(let snapshot, _, _, let diagnostics) = quality else {
            return XCTFail("recoverable out-of-order bars must remain eligible, got \(quality)")
        }
        XCTAssertTrue(diagnostics.contains(.outOfOrderTimestamps))
        XCTAssertFalse(diagnostics.isBlocking(.outOfOrderTimestamps))
        XCTAssertGreaterThanOrEqual(diagnostics.closedBarCount, AgentKlineQualityDiagnostics.minimumModelClosedBarCount)

        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = await runSession(
            snapshot: snapshot,
            diagnostics: diagnostics,
            client: client,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 1)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertNotNil(session.outcome, "recovered out-of-order bars must finish")
    }

    @MainActor
    func testRecoveredDuplicateBarsWithOneToNineteenSkipBothStages() async throws {
        var window = try closedWindow(closedCount: 19)
        let last = try XCTUnwrap(window.bars.last)
        window.bars[window.bars.count - 2] = last

        let quality = evaluate(bars: window.bars, now: window.now)
        guard case .eligible(let snapshot, _, _, let diagnostics) = quality else {
            return XCTFail("recoverable duplicate bars must retain local output, got \(quality)")
        }
        XCTAssertTrue(diagnostics.contains(.duplicateTimestamps))
        XCTAssertFalse(diagnostics.isBlocking(.duplicateTimestamps))
        XCTAssertEqual(diagnostics.closedBarCount, 18)

        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let session = await runSession(
            snapshot: snapshot,
            diagnostics: diagnostics,
            client: client,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 0)
        XCTAssertEqual(client.callCount, 0)
        XCTAssertNil(session.outcome, "recovered sub-20 bars must complete locally")
        XCTAssertEqual(session.conclusion, .locallyCompleted(closedBarCount: 18))
        XCTAssertEqual(candleCount(of: session), 18)
        XCTAssertNotNil(session.deterministicSummary)
        XCTAssertEqual(session.progress.status(for: .localFeatures).detail, .partial)
        XCTAssertEqual(session.progress.status(for: .stage1).state, .skipped)
        XCTAssertEqual(session.progress.status(for: .stage2).state, .skipped)
    }

    @MainActor
    func testTwentyTo119BarsContinueToStage1WithCount() async throws {
        let window = try closedWindow(closedCount: 40)
        let quality = evaluate(bars: window.bars, now: window.now)
        guard case .eligible(let snapshot, _, _, let diagnostics) = quality else {
            return XCTFail("40-bar window must be eligible, got \(quality)")
        }
        XCTAssertEqual(diagnostics.closedBarCount, 40)
        XCTAssertTrue(diagnostics.contains(.insufficientClosedBars))
        XCTAssertFalse(diagnostics.isBlocking(.insufficientClosedBars))

        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = await runSession(
            snapshot: snapshot,
            diagnostics: diagnostics,
            client: client,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 1)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(candleCount(of: session), 40)
    }

    @MainActor
    func testOneToNineteenBarsSkipBothStagesWithZeroClientCalls() async throws {
        let window = try closedWindow(closedCount: 19)
        let quality = evaluate(bars: window.bars, now: window.now)
        guard case .eligible(let snapshot, _, _, let diagnostics) = quality else {
            return XCTFail("19-bar window must still produce a snapshot, got \(quality)")
        }
        XCTAssertEqual(diagnostics.closedBarCount, 19)
        XCTAssertFalse(diagnostics.entersModelStages)

        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let session = await runSession(
            snapshot: snapshot,
            diagnostics: diagnostics,
            client: client,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 0)
        XCTAssertEqual(client.callCount, 0)
        XCTAssertNil(session.outcome, "expected local completion")
        XCTAssertEqual(session.conclusion, .locallyCompleted(closedBarCount: 19))
        XCTAssertEqual(candleCount(of: session), 19)
        XCTAssertNotNil(session.deterministicSummary)
        XCTAssertEqual(session.progress.status(for: .localFeatures).state, .completed)
        XCTAssertEqual(session.progress.status(for: .localFeatures).detail, .partial)
        XCTAssertEqual(session.progress.status(for: .stage1).state, .skipped)
        XCTAssertEqual(session.progress.status(for: .stage2).state, .skipped)
        XCTAssertTrue(session.progress.diagnostics.contains(.insufficientClosedBars))
        XCTAssertFalse(session.progress.diagnostics.isBlocking(.insufficientClosedBars))
    }

    @MainActor
    func testContinuityGapFetchUsesRepositoryAndConstructsClient() async throws {
        var window = try closedWindow(closedCount: RepositoryKlineMapping.requiredClosedBarCount + 1)
        window.bars.remove(at: window.bars.count - 8)
        let repository = RecordingKlineRepository(result: .success(window.bars))
        let quality = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: shenzhen,
            repository: repository,
            dataSourceKind: .automatic,
            now: window.now,
            calendar: calendar
        )
        XCTAssertEqual(repository.calls.count, 1)
        XCTAssertEqual(repository.calls.first?.count, RepositoryKlineMapping.fetchBarCount)
        guard case .eligible(let snapshot, _, _, let diagnostics) = quality else {
            return XCTFail("fetched continuity-gap window must remain eligible, got \(quality)")
        }
        XCTAssertTrue(diagnostics.contains(.continuityGap))

        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = await runSession(
            snapshot: snapshot,
            diagnostics: diagnostics,
            client: client,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 1)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
    }

    @MainActor
    func testZeroUsableBarsFailWithoutConstructingClient() async throws {
        let quality = evaluate(bars: [], now: Date())
        guard case .failed(let failure) = quality else {
            return XCTFail("zero bars must fail, got \(quality)")
        }
        XCTAssertTrue(failure.issueCodes.contains(.emptyBars))

        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let constructed = CallCounter()
        let core = coreSettings()
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: { .failed(.repository(failure)) },
            makeClient: {
                constructed.count += 1
                return client
            },
            coreSettings: { core },
            providerKind: { .deepseek },
            hasCredential: { true },
            traceDirectory: traceDirectory
        ))
        await session.start()

        XCTAssertEqual(constructed.count, 0)
        XCTAssertEqual(client.callCount, 0)
        XCTAssertEqual(session.activeFailure?.category, .unavailableData)
    }

    @MainActor
    private func runSession(
        snapshot: AnalysisSnapshot,
        diagnostics: AgentKlineQualityDiagnostics,
        client: AgentReplayStreamingClient,
        constructed: inout Int
    ) async -> AgentAnalysisPageSession {
        let counter = CallCounter()
        let core = coreSettings()
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: {
                .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: diagnostics
                )
            },
            makeClient: {
                counter.count += 1
                return client
            },
            coreSettings: { core },
            providerKind: { .deepseek },
            hasCredential: { true },
            traceDirectory: traceDirectory
        ))
        await session.start()
        constructed += counter.count
        return session
    }

    /// The daily-K-line step publishes its closed bar count as step detail.
    @MainActor
    private func candleCount(of session: AgentAnalysisPageSession) -> Int? {
        guard case .candleCount(let count)? = session.progress.status(for: .dailyKline).detail else {
            return nil
        }
        return count
    }

    private func evaluate(bars: [KLineBar], now: Date) -> RepositoryKlineQualityOutcome {
        let facts = try! RepositoryKlineQualityPipeline.makeFetchFacts(
            security: shenzhen,
            dataSourceKind: .automatic,
            repositoryName: "routing-repository",
            repositoryCacheIdentity: "routing-repository"
        ).get()
        return RepositoryKlineQualityPipeline.evaluate(
            bars: bars,
            security: shenzhen,
            fetch: facts,
            now: now,
            calendar: calendar
        )
    }

    private func emptyLoad() throws -> AgentSnapshotLoadResult {
        let outcome = evaluate(bars: [], now: Date())
        guard case .failed(let failure) = outcome else {
            XCTFail("expected empty quality failure, got \(outcome)")
            throw OutcomeError.unexpected
        }
        return .failed(.repository(failure))
    }

    private func coreSettings() -> AgentCoreSettings {
        var settings = AgentCoreSettings()
        settings.provider.model = "replay-model"
        settings.provider.baseURL = "https://example.invalid/v1"
        settings.provider.apiKey = ""
        settings.provider.contextWindow = 128_000
        settings.general.decisionStance = .conservative
        settings.general.enableNextBarPrediction = false
        settings.validation.retryEnabled = true
        settings.validation.retryMax = 2
        settings.validation.retryMaxSemantic = 1
        settings.validation.retryStage2 = true
        return settings
    }

    private func validStage1JSON() -> String {
        compactJSON([
            "cycle_position": "normal_channel",
            "direction": "bearish",
            "diagnosis_confidence": 0.55,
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

    private func closedWindow(closedCount: Int) throws -> (bars: [KLineBar], now: Date) {
        let dates = try tradingDates(count: closedCount)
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

    private func tradingDates(count: Int) throws -> [Date] {
        let session = RepositoryKlineMapping.sessionRules(for: shenzhen.market)
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: shenzhen.market.exchangeTimeZone)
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

    private enum OutcomeError: Error { case unexpected }

    private final class CallCounter: Sendable {
        private let storage = OSAllocatedUnfairLock(initialState: 0)

        var count: Int {
            get { storage.withLock { $0 } }
            set { storage.withLock { $0 = newValue } }
        }
    }

    private final class RecordingKlineRepository: MarketDataProvider {
        let name = "routing-repository"
        let cacheIdentity = "routing-repository"
        let result: Result<[KLineBar], Error>
        private let recordedCalls = OSAllocatedUnfairLock<[(period: KLinePeriod, count: Int, adjust: KLineAdjust)]>(initialState: [])

        var calls: [(period: KLinePeriod, count: Int, adjust: KLineAdjust)] {
            recordedCalls.withLock { $0 }
        }

        init(result: Result<[KLineBar], Error>) {
            self.result = result
        }

        func kline(
            for security: SecurityID,
            period: KLinePeriod,
            count: Int,
            adjust: KLineAdjust
        ) async throws -> [KLineBar] {
            recordedCalls.withLock { $0.append((period, count, adjust)) }
            return try result.get()
        }

        func quotes(for securities: [SecurityID]) async throws -> [Quote] { [] }
        func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
            throw DataSourceError.unsupported(capability: "快照", provider: name)
        }
        func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
            throw DataSourceError.unsupported(capability: "分时", provider: name)
        }
        func tickTrades(for security: SecurityID) async throws -> [TickTrade] {
            throw DataSourceError.unsupported(capability: "逐笔", provider: name)
        }
        func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
            throw DataSourceError.unsupported(capability: "排行榜", provider: name)
        }
        func boards(kind: BoardKind) async throws -> [BoardItem] {
            throw DataSourceError.unsupported(capability: "板块", provider: name)
        }
        func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
            throw DataSourceError.unsupported(capability: "成分股", provider: name)
        }
        func search(keyword: String) async throws -> [SearchResult] { [] }
        func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
            throw DataSourceError.unsupported(capability: "资讯", provider: name)
        }
        func profile(for security: SecurityID) async throws -> StockProfile {
            throw DataSourceError.unsupported(capability: "概况", provider: name)
        }
        func ipoCalendar() async throws -> [IPOItem] {
            throw DataSourceError.unsupported(capability: "新股", provider: name)
        }
        func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
            throw DataSourceError.unsupported(capability: "股池", provider: name)
        }
    }

}
