import XCTest
import os
@testable import Finance

/// Session-level contract for the analysis page. The seam under test is the
/// constructor injection (load / makeClient / settings closures) plus the
/// public actions (start / retry / sendFollowUp / cancel) and read-only
/// state. Tests assert observable behavior only — never internal callbacks.
@MainActor
final class FinanceAgentAnalysisPageSessionTests: XCTestCase {
    private let shenzhen = SecurityID(market: .sz, code: "000001")
    private let calendar = CompositeTradingCalendar()
    private nonisolated(unsafe) var traceDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        traceDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("abd01-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: traceDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let traceDirectory {
            try? FileManager.default.removeItem(at: traceDirectory)
        }
        try super.tearDownWithError()
    }

    // MARK: - Base analysis

    func testStartSealsConclusionAndPublishesReadOnlyState() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = makeSession(snapshot: snapshot, client: client)

        await session.start()
        await settle()

        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(session.outcome?.noPlanSource, .modelResult)
        guard case .referencePlan(let result, let showsBadge) = session.conclusion else {
            return XCTFail("an explicit model no-order must publish a badged reference-plan conclusion")
        }
        XCTAssertEqual(result?.reasoning, "等待更清晰的结构。")
        XCTAssertNil(result?.direction, "a no-order carries no plan half")
        XCTAssertTrue(showsBadge)
        XCTAssertNotNil(session.diagnosis)
        XCTAssertNotNil(session.deterministicSummary)
        XCTAssertNotNil(session.basis)
        XCTAssertTrue(session.rewrites.isEmpty)
        XCTAssertNil(session.activeFailure)
        XCTAssertFalse(session.isAnalysisStreaming)
        XCTAssertTrue(session.showsFollowUp)
        XCTAssertEqual(session.remainingSuggestions, AgentFollowUpSuggestion.allCases)
        XCTAssertEqual(client.callCount, 2)
    }

    func testProgressPassesEachStepThroughInProgressToCompleted() async throws {
        let snapshot = try eligibleSnapshot()
        let loadEntry = AsyncSignal()
        let loadGate = ReleaseGate()
        let stageOneEntry = AsyncSignal()
        let stageOneGate = ReleaseGate()
        let stageTwoEntry = AsyncSignal()
        let stageTwoGate = ReleaseGate()
        let client = GatedStreamingClient([
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: validStage1JSON()),
                entered: stageOneEntry,
                gate: stageOneGate
            ),
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
                entered: stageTwoEntry,
                gate: stageTwoGate
            ),
        ])
        let session = makeSession(
            snapshot: snapshot,
            client: client,
            load: {
                await loadEntry.ping()
                await loadGate.wait()
                return .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                )
            }
        )

        let run = Task { await session.start() }

        // Parked inside the data load: configuration has completed and the
        // daily-K-line step is published in flight.
        await loadEntry.wait()
        let dailyInFlight = await waitUntil {
            session.progress.status(for: .dailyKline).state == .inProgress
        }
        XCTAssertTrue(dailyInFlight)
        XCTAssertEqual(session.progress.status(for: .configuration).state, .completed)
        XCTAssertEqual(session.progress.status(for: .localFeatures).state, .waiting)
        await loadGate.open()

        // Parked inside the Stage-One model call: local features have
        // completed and Stage One is published in flight.
        await stageOneEntry.wait()
        let stageOneInFlight = await waitUntil {
            session.progress.status(for: .stage1).state == .inProgress
        }
        XCTAssertTrue(stageOneInFlight)
        XCTAssertEqual(session.progress.status(for: .localFeatures).state, .completed)
        XCTAssertEqual(session.progress.status(for: .stage2).state, .waiting)
        await stageOneGate.open()

        // Parked inside the Stage-Two model call: Stage One has completed and
        // Stage Two is published in flight.
        await stageTwoEntry.wait()
        let stageTwoInFlight = await waitUntil {
            session.progress.status(for: .stage2).state == .inProgress
        }
        XCTAssertTrue(stageTwoInFlight)
        XCTAssertEqual(session.progress.status(for: .stage1).state, .completed)
        await stageTwoGate.open()

        await run.value
        await settle()

        for step in AgentAnalysisPipelineStep.allCases {
            XCTAssertEqual(
                session.progress.status(for: step).state,
                .completed,
                "final progress must complete \(step.rawValue)"
            )
        }
    }

    func testStageTwoStreamIsALivenessFlagAndRawJSONStaysInsideTheSession() async throws {
        let snapshot = try eligibleSnapshot()
        let frame = snapshot.asKlineFrame()
        let tick = try XCTUnwrap(MarketFeatures.inferPriceTick(frame))
        let k1 = try XCTUnwrap(frame.bars.first { $0.seq == 1 })
        let expectedEntry = ((k1.high + tick) / tick).rounded() * tick
        let stageTwoEntry = AsyncSignal()
        let client = GatedStreamingClient([
            GatedStreamingClient.Call(reply: AgentScriptedLLMReply(content: validStage1JSON())),
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(
                    content: validStage2BreakoutJSON(entry: 1.23, stop: expectedEntry - 1, takeProfit: expectedEntry + 1),
                    chunks: ["{\"decision\":", "{\"entry_price\":1.23}"]
                ),
                entered: stageTwoEntry
            ),
        ])
        let session = makeSession(snapshot: snapshot, client: client)

        let run = Task { await session.start() }
        await stageTwoEntry.wait()

        // While stage 2 streams its JSON contract the page only exposes a
        // liveness flag; no transcript surface accumulates the raw tokens.
        let satisfied = await waitUntil { session.isAnalysisStreaming }
        XCTAssertTrue(satisfied)
        XCTAssertTrue(session.followUpStreaming.isEmpty)

        await run.value

        XCTAssertFalse(session.isAnalysisStreaming)
        // The raw contract is observable only through the typed conclusion:
        // a structured result card and a typed program-rewrite diff.
        guard case .referencePlan(let result, _)? = session.conclusion else {
            return XCTFail("a sealed breakout must publish a reference-plan conclusion")
        }
        XCTAssertEqual(result?.reasoning, "突破最近高点。")
        let rewrite = try XCTUnwrap(session.rewrites.first { $0.field == .entryPrice })
        XCTAssertTrue(rewrite.before.contains("1.23"))
        XCTAssertEqual(rewrite.reason, .entryBasisExtreme)
        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
    }

    func testRetryAtModelBoundaryReusesValidatedSnapshotWithoutRepositoryRead() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(error: .transport("网络错误：offline")),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let loads = Counter()
        let core = coreSettings()
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: {
                let count = loads.increment()
                if count > 1 { throw OutcomeError.unexpected }
                return .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                )
            },
            makeClient: { client },
            coreSettings: { core },
            providerKind: { .deepseek },
            hasCredential: { true },
            followUpSessionFactory: self.unusedFollowUpFactory(),
            traceDirectory: traceDirectory
        ))

        await session.start()
        let satisfied = await waitUntil { session.activeFailure?.recovery == .retry(.stage1) }
        XCTAssertTrue(satisfied, "stage-one transport errors must surface a retryable failure")
        XCTAssertFalse(session.showsFollowUp)

        await session.retry(at: .stage1)
        await settle()

        XCTAssertEqual(loads.count, 1, "a model-boundary retry must not read the repository again")
        XCTAssertEqual(client.callCount, 3)
        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(session.conclusion?.isBadged, true)
    }

    func testMissingConfigurationFailsBeforeLoadOrClient() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let loads = Counter()
        let constructed = Counter()
        var settings = coreSettings()
        settings.provider.model = ""
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: {
                loads.increment()
                throw OutcomeError.unexpected
            },
            makeClient: {
                constructed.increment()
                return client
            },
            coreSettings: { settings },
            providerKind: { .deepseek },
            hasCredential: { true },
            followUpSessionFactory: self.unusedFollowUpFactory(),
            traceDirectory: traceDirectory
        ))
        _ = snapshot

        await session.start()
        await settle()

        XCTAssertEqual(session.activeFailure?.category, .configuration)
        XCTAssertEqual(session.activeFailure?.reason, .missingModel)
        XCTAssertEqual(session.activeFailure?.recovery, .settings)
        XCTAssertEqual(loads.count, 0)
        XCTAssertEqual(constructed.count, 0)
        XCTAssertEqual(client.callCount, 0)
        XCTAssertEqual(session.progress.status(for: .configuration).state, .failed)
    }

    // MARK: - Full sequence: start → retry → follow-up → cancel

    func testStartRetryFollowUpCancelSequence() async throws {
        let snapshot = try eligibleSnapshot()
        let baseEntry = AsyncSignal()
        let followUpEntry = AsyncSignal()
        let cancelledEntry = AsyncSignal()
        let cancelledGate = ReleaseGate()
        let baseClient = GatedStreamingClient([
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(error: .transport("网络错误：offline")),
                entered: baseEntry
            ),
            GatedStreamingClient.Call(reply: AgentScriptedLLMReply(content: validStage1JSON())),
            GatedStreamingClient.Call(reply: AgentScriptedLLMReply(content: validStage2NoOrderJSON())),
        ])
        // One chat serves every follow-up on the page; its client replays the
        // first answer and then parks the second question on a held gate.
        let followUpClient = GatedStreamingClient([
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: "方向由五信号投票裁定。"),
                entered: followUpEntry
            ),
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: "should-not-land"),
                entered: cancelledEntry,
                gate: cancelledGate,
                lateChunkAfterGate: "late-chunk"
            ),
        ])
        let session = makeSession(
            snapshot: snapshot,
            client: baseClient,
            followUpFactory: AgentFollowUpSessionFactory { _, _ in followUpClient }
        )

        // start — fails at stage one (network).
        await session.start()
        let satisfied = await waitUntil { session.activeFailure?.recovery == .retry(.stage1) }
        XCTAssertTrue(satisfied)

        // retry — the base run seals a conclusion.
        await session.retry(at: .stage1)
        let satisfied2 = await waitUntil { session.conclusion?.isBadged == true }
        XCTAssertTrue(satisfied2)
        XCTAssertTrue(session.showsFollowUp)

        // follow-up — a question is answered in the transcript.
        session.sendFollowUp("程序投票的方向依据是什么？", suggestion: .direction)
        let satisfied3 = await waitUntil { session.followUpTurns.first?.assistantText == "方向由五信号投票裁定。" }
        XCTAssertTrue(satisfied3)
        XCTAssertEqual(session.askedSuggestions, [.direction])
        XCTAssertEqual(session.followUpTurns.map(\.userText), ["程序投票的方向依据是什么？"])

        // cancel — an in-flight follow-up stops and leaves the turn reusable.
        session.sendFollowUp("结构失效位在哪，破了意味着什么？", suggestion: .invalidation)
        await cancelledEntry.wait()
        session.cancel()
        await cancelledGate.open()
        await settle()

        XCTAssertFalse(session.isFollowUpStreaming)
        XCTAssertEqual(session.followUpTurns.count, 2)
        XCTAssertEqual(session.followUpTurns[0].assistantText, "方向由五信号投票裁定。")
        XCTAssertEqual(session.followUpTurns[1].assistantText, "")
        XCTAssertTrue(session.followUpStreaming.isEmpty)
        let secondTurn = try XCTUnwrap(session.followUpTurns[1])
        XCTAssertNil(secondTurn.failure)
        let sawCancellation = await followUpClient.sawCancellation()
        let lateChunkDelivered = await followUpClient.lateChunkDelivered()
        XCTAssertTrue(sawCancellation)
        XCTAssertTrue(lateChunkDelivered)
    }

    // MARK: - Stale-visit discipline

    func testStaleCallbacksFromAReplacedVisitDoNotLand() async throws {
        let snapshot = try eligibleSnapshot()
        let firstEntry = AsyncSignal()
        let firstGate = ReleaseGate()
        let secondEntry = AsyncSignal()
        let secondGate = ReleaseGate()
        let client = GatedStreamingClient([
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: validStage1JSON()),
                entered: firstEntry,
                gate: firstGate,
                lateChunkAfterGate: "stale-stage-one-chunk"
            ),
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: validStage1JSON()),
                entered: secondEntry,
                gate: secondGate
            ),
            GatedStreamingClient.Call(reply: AgentScriptedLLMReply(content: validStage2NoOrderJSON())),
        ])
        let session = makeSession(snapshot: snapshot, client: client)

        let first = Task { await session.start() }
        await firstEntry.wait()
        // Replacement: a second visit cancels the first while it is parked
        // inside the model client.
        let second = Task { await session.start() }
        await secondEntry.wait()
        let satisfied = await waitUntil { session.progress.status(for: .stage1).state == .inProgress }
        XCTAssertTrue(satisfied)

        // Release the replaced visit: its late stream callback and its
        // cancellation finishes must not write into the new visit.
        await firstGate.open()
        await first.value
        await settle()

        XCTAssertEqual(
            session.progress.status(for: .stage1).state,
            .inProgress,
            "a replaced visit must not overwrite the current visit's progress"
        )
        XCTAssertNil(
            session.activeFailure,
            "a replaced visit's late failure must not surface anywhere in progress"
        )

        await secondGate.open()
        await second.value
        await settle()
        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(session.progress.status(for: .stage1).state, .completed)
    }

    func testCancelStopsInFlightRunAndRejectsLateCallbacks() async throws {
        let snapshot = try eligibleSnapshot()
        let stageTwoEntry = AsyncSignal()
        let stageTwoGate = ReleaseGate()
        let client = GatedStreamingClient([
            GatedStreamingClient.Call(reply: AgentScriptedLLMReply(content: validStage1JSON())),
            GatedStreamingClient.Call(
                reply: AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
                entered: stageTwoEntry,
                gate: stageTwoGate,
                lateChunkAfterGate: "late-stage-two-chunk"
            ),
        ])
        let session = makeSession(snapshot: snapshot, client: client)

        let run = Task { await session.start() }
        await stageTwoEntry.wait()
        let satisfied = await waitUntil { session.progress.status(for: .stage2).state == .inProgress }
        XCTAssertTrue(satisfied)
        let frozen = session.progress

        session.cancel()
        await stageTwoGate.open()
        await run.value
        await settle()

        let sawCancellation = await client.sawCancellation()
        let sawTokenCancellation = await client.sawTokenCancellation()
        let lateChunkDelivered = await client.lateChunkDelivered()
        let callCount = await client.callCount()
        XCTAssertTrue(sawCancellation)
        XCTAssertTrue(sawTokenCancellation)
        XCTAssertTrue(lateChunkDelivered)
        XCTAssertEqual(session.progress, frozen, "late writes from a cancelled visit must not land")
        XCTAssertNil(session.activeFailure, "cancellation must not surface as a failure card")
        XCTAssertNil(session.conclusion)
        XCTAssertNil(session.outcome)
        XCTAssertEqual(callCount, 2)
    }

    // MARK: - Settings recovery

    func testSettingsRepairRestartsBaseAnalysisFromConfigurationFailure() async throws {
        let snapshot = try eligibleSnapshot()
        let settings = MutableSettings(coreSettings())
        settings.update { $0.provider.model = "" }
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: {
                .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                )
            },
            makeClient: { client },
            coreSettings: { settings.get() },
            providerKind: { .deepseek },
            hasCredential: { true },
            followUpSessionFactory: self.unusedFollowUpFactory(),
            traceDirectory: traceDirectory
        ))

        await session.start()
        XCTAssertEqual(session.activeFailure?.reason, .missingModel)
        XCTAssertEqual(client.callCount, 0)

        session.beginSettingsRecovery(.baseAnalysis)
        settings.update { $0.provider.model = "replay-model" }
        await session.finishSettingsRecovery()

        let satisfied = await waitUntil { session.outcome?.terminalStatus?.rawValue == "succeeded" }
        XCTAssertTrue(satisfied)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertEqual(session.conclusion?.isBadged, true)
    }

    func testFollowUpSettingsRepairKeepsTranscriptAndMakesFailedTurnRetryable() async throws {
        let snapshot = try eligibleSnapshot()
        let baseClient = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let firstEntry = AsyncSignal()
        let repairedEntry = AsyncSignal()
        let followUps = FollowUpClientQueue(clients: [
            GatedStreamingClient([
                GatedStreamingClient.Call(
                    reply: AgentScriptedLLMReply(error: .http(status: 401, body: "invalid key")),
                    entered: firstEntry
                ),
            ]),
            GatedStreamingClient([
                GatedStreamingClient.Call(
                    reply: AgentScriptedLLMReply(content: "repaired reply"),
                    entered: repairedEntry
                ),
            ]),
        ])
        let session = makeSession(
            snapshot: snapshot,
            client: baseClient,
            followUpFactory: AgentFollowUpSessionFactory { _, _ in followUps.next() }
        )

        await session.start()
        await settle()
        XCTAssertTrue(session.showsFollowUp)

        session.sendFollowUp("程序投票的方向依据是什么？", suggestion: .direction)
        let satisfied = await waitUntil { session.followUpTurns.first?.failure?.recovery == .settings }
        XCTAssertTrue(satisfied)

        session.beginSettingsRecovery(.followUp)
        await session.finishSettingsRecovery()

        // Repairing from a follow-up failure must not restart the base run.
        XCTAssertEqual(baseClient.callCount, 2)
        XCTAssertEqual(session.followUpTurns.map(\.userText), ["程序投票的方向依据是什么？"])
        XCTAssertEqual(session.followUpTurns[0].failure?.recovery, .retry)

        session.retry(followUpTurn: session.followUpTurns[0].id)
        let satisfied2 = await waitUntil { session.followUpTurns.first?.assistantText == "repaired reply" }
        XCTAssertTrue(satisfied2)
        XCTAssertNil(session.followUpTurns[0].failure)
        XCTAssertFalse(session.isFollowUpStreaming)
    }

    func testSettingsDismissalWithoutRepairPreservesTranscriptAndDoesNotRestart() async throws {
        let snapshot = try eligibleSnapshot()
        let baseClient = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let failureEntry = AsyncSignal()
        let followUps = FollowUpClientQueue(clients: [
            GatedStreamingClient([
                GatedStreamingClient.Call(
                    reply: AgentScriptedLLMReply(error: .http(status: 401, body: "invalid key")),
                    entered: failureEntry
                ),
            ]),
        ])
        let settings = MutableSettings(coreSettings())
        let session = AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: {
                .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                )
            },
            makeClient: { baseClient },
            coreSettings: { settings.get() },
            providerKind: { .deepseek },
            hasCredential: { true },
            followUpSessionFactory: AgentFollowUpSessionFactory { _, _ in followUps.next() },
            traceDirectory: traceDirectory
        ))

        await session.start()
        session.sendFollowUp("程序投票的方向依据是什么？", suggestion: .direction)
        let satisfied = await waitUntil { session.followUpTurns.first?.failure?.recovery == .settings }
        XCTAssertTrue(satisfied)

        // Settings are still broken at dismissal: nothing restarts, the sent
        // question and its failure stay exactly as they were.
        settings.update { $0.provider.model = "" }
        session.beginSettingsRecovery(.followUp)
        await session.finishSettingsRecovery()
        await settle()

        XCTAssertEqual(baseClient.callCount, 2)
        XCTAssertEqual(session.followUpTurns.count, 1)
        XCTAssertEqual(session.followUpTurns[0].failure?.recovery, .settings)
        XCTAssertEqual(session.outcome?.terminalStatus?.rawValue, "succeeded")
    }

    // MARK: - Helpers

    private func makeSession(
        snapshot: AnalysisSnapshot,
        client: any LLMStreamingClient,
        followUpFactory: AgentFollowUpSessionFactory? = nil,
        load: (@MainActor @Sendable () async throws -> AgentSnapshotLoadResult)? = nil
    ) -> AgentAnalysisPageSession {
        let core = coreSettings()
        let followUp = followUpFactory ?? unusedFollowUpFactory()
        let traceDirectory = self.traceDirectory
        return AgentAnalysisPageSession(security: shenzhen, dependencies: .init(
            load: load ?? {
                .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                )
            },
            makeClient: { client },
            coreSettings: { core },
            providerKind: { .deepseek },
            hasCredential: { true },
            followUpSessionFactory: followUp,
            traceDirectory: traceDirectory
        ))
    }

    private func unusedFollowUpFactory() -> AgentFollowUpSessionFactory {
        AgentFollowUpSessionFactory { _, _ in AgentReplayStreamingClient(replies: []) }
    }

    /// Polls a main-actor condition until it holds or the timeout elapses.
    /// Completion writes cross an actor round-trip, so tests wait on the
    /// observable condition instead of fixed yields.
    @discardableResult
    private func waitUntil(
        timeout: TimeInterval = 2,
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return condition()
    }

    /// Gives already-dispatched writes a bounded window to land before a
    /// negative assertion checks that they never did.
    private func settle() async {
        try? await Task.sleep(nanoseconds: 150_000_000)
        for _ in 0..<4 {
            await SettleDrain().drain()
        }
    }

    private actor SettleDrain {
        func drain() async {
            await Task.yield()
        }
    }

    private final class Counter: Sendable {
        private let value = OSAllocatedUnfairLock(initialState: 0)

        var count: Int {
            value.withLock { $0 }
        }

        @discardableResult
        func increment() -> Int {
            value.withLock { current in
                current += 1
                return current
            }
        }
    }

    private final class MutableSettings: Sendable {
        private let value: OSAllocatedUnfairLock<AgentCoreSettings>

        init(_ value: AgentCoreSettings) {
            self.value = OSAllocatedUnfairLock(initialState: value)
        }

        func get() -> AgentCoreSettings {
            value.withLock { $0 }
        }

        func update(_ mutate: @Sendable (inout AgentCoreSettings) -> Void) {
            value.withLock { mutate(&$0) }
        }
    }

    private final class FollowUpClientQueue: Sendable {
        private let clients: OSAllocatedUnfairLock<[any LLMStreamingClient]>

        init(clients: [any LLMStreamingClient]) {
            self.clients = OSAllocatedUnfairLock(initialState: clients)
        }

        func next() -> any LLMStreamingClient {
            clients.withLock { queue in
                queue.isEmpty
                    ? AgentReplayStreamingClient(replies: [])
                    : queue.removeFirst()
            }
        }

        func peek(_ index: Int) -> (any LLMStreamingClient)? {
            clients.withLock { $0.indices.contains(index) ? $0[index] : nil }
        }
    }

    /// Replays scripted replies with optional per-call gates. A call parked on
    /// its gate can outlive its visit, and `lateChunkAfterGate` is delivered
    /// even after cancellation to prove late stream callbacks cannot land.
    private final class GatedStreamingClient: LLMStreamingClient, Sendable {
        struct Call: Sendable {
            var reply: AgentScriptedLLMReply = AgentScriptedLLMReply()
            var entered: AsyncSignal? = nil
            var gate: ReleaseGate? = nil
            var lateChunkAfterGate: String? = nil
        }

        private let state = State()
        private let calls: [Call]

        init(_ calls: [Call]) {
            self.calls = calls
        }

        func callCount() async -> Int { await state.count }
        func sawCancellation() async -> Bool { await state.sawCancellation }
        func sawTokenCancellation() async -> Bool { await state.sawTokenCancellation }
        func lateChunkDelivered() async -> Bool { await state.lateChunkDelivered }

        func streamChat(
            messages: [ChatMessage],
            provider: ProviderSettings,
            cancel: CancelToken,
            onReasoning: @escaping @Sendable (String) -> Void,
            onContent: @escaping @Sendable (String) -> Void
        ) async throws -> AIReply {
            let index = await state.recordCall()
            let call = calls.indices.contains(index)
                ? calls[index]
                : Call(reply: AgentScriptedLLMReply(error: .transport("replay exhausted")))
            await call.entered?.ping()
            if let gate = call.gate { await gate.wait() }
            if let late = call.lateChunkAfterGate {
                await state.recordLateChunk()
                onContent(late)
            }
            if cancel.isCancelled || Task.isCancelled {
                await state.recordCancellation(tokenWasCancelled: cancel.isCancelled)
                throw LLMError.cancelled
            }
            if let error = call.reply.error { throw error }
            if !call.reply.reasoning.isEmpty { onReasoning(call.reply.reasoning) }
            let chunks = call.reply.chunks ?? (call.reply.content.isEmpty ? [] : [call.reply.content])
            for chunk in chunks where !chunk.isEmpty {
                onContent(chunk)
            }
            return AIReply(content: call.reply.content, reasoningContent: call.reply.reasoning, usage: AIUsage())
        }

        private actor State {
            private(set) var count = 0
            private(set) var sawCancellation = false
            private(set) var sawTokenCancellation = false
            private(set) var lateChunkDelivered = false

            func recordCall() -> Int {
                count += 1
                return count - 1
            }

            func recordCancellation(tokenWasCancelled: Bool) {
                sawCancellation = true
                sawTokenCancellation = sawTokenCancellation || tokenWasCancelled
            }

            func recordLateChunk() {
                lateChunkDelivered = true
            }
        }
    }

    private actor AsyncSignal {
        private var continuation: CheckedContinuation<Void, Never>?
        private var pinged = false

        func ping() {
            pinged = true
            continuation?.resume()
            continuation = nil
        }

        func wait() async {
            if pinged { return }
            await withCheckedContinuation { continuation = $0 }
        }
    }

    private actor ReleaseGate {
        private var opened = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            if opened { return }
            await withCheckedContinuation { waiters.append($0) }
        }

        func open() {
            opened = true
            let pending = waiters
            waiters.removeAll()
            pending.forEach { $0.resume() }
        }
    }

    // MARK: - Fixtures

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

    private func eligibleSnapshot() throws -> AnalysisSnapshot {
        let window = try closedWindow(for: shenzhen)
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: shenzhen,
            dataSourceKind: .automatic,
            repositoryName: "session-repository",
            repositoryCacheIdentity: "session-repository"
        ).get()
        let outcome = RepositoryKlineQualityPipeline.evaluate(
            bars: window.bars,
            security: shenzhen,
            fetch: facts,
            now: window.now,
            calendar: calendar
        )
        guard case .eligible(let snapshot, _, _, _) = outcome else {
            XCTFail("expected eligible snapshot, got \(outcome)")
            throw OutcomeError.unexpected
        }
        return snapshot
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

    private func validStage2BreakoutJSON(entry: Double, stop: Double, takeProfit: Double) -> String {
        compactJSON([
            "decision": [
                "order_type": "突破单",
                "order_direction": "做多",
                "entry_basis_bar": "K1",
                "entry_basis_extreme": "low",
                "entry_price": entry,
                "stop_loss_price": stop,
                "take_profit_price": takeProfit,
                "reasoning": "突破最近高点。",
                "diagnosis_confidence": 0.55,
                "diagnosis_confidence_reasoning": "通道完好。",
                "trade_confidence": 0.4,
                "trade_confidence_reasoning": "等待突破。",
                "key_factors": ["高点"],
                "watch_points": ["失效"],
                "risk_assessment": "按依据棒重算",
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

    private func compactJSON(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [])
        return String(data: data, encoding: .utf8)!
    }

    private func closedWindow(
        for security: SecurityID,
        closedCount: Int = RepositoryKlineMapping.requiredClosedBarCount
    ) throws -> (bars: [KLineBar], now: Date) {
        let dates = try tradingDates(for: security, count: closedCount)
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

    private func tradingDates(for security: SecurityID, count: Int) throws -> [Date] {
        let session = RepositoryKlineMapping.sessionRules(for: security.market)
        let start = try XCTUnwrap(sessionStart(for: security.market))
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
        XCTAssertEqual(dates.count, count)
        return dates
    }

    private func sessionStart(for market: Market) throws -> Date {
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd", timeZone: market.exchangeTimeZone)
        return try XCTUnwrap(formatter.date(from: "2025-06-03"))
    }

    private enum OutcomeError: Error { case unexpected }
}
