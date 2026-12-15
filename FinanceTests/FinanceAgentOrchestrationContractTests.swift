import XCTest
import os
@testable import Finance

final class FinanceAgentOrchestrationContractTests: XCTestCase {
    private let shenzhen = SecurityID(market: .sz, code: "000001")
    private let calendar = CompositeTradingCalendar()
    private var traceDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        traceDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fa06-orchestration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: traceDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let traceDirectory {
            try? FileManager.default.removeItem(at: traceDirectory)
        }
        AgentOutboundConfirmationStore.reset()
        try super.tearDownWithError()
    }

    // MARK: - HK / US fixture windows

    func testAgentFixtureQualityOutcomeIsEligibleForHongKongAndUnitedStates() {
#if DEBUG
        let securities = [
            SecurityID(market: .hk, code: "00700"),
            SecurityID(market: .us, code: "AAPL"),
        ]
        for security in securities {
            guard let outcome = AgentUITestFixtures.qualityOutcome(for: security) else {
                XCTFail("fixture window missing for \(security.id)")
                continue
            }
            guard case .eligible(let snapshot, _, _, _) = outcome else {
                XCTFail("expected eligible fixture for \(security.id), got \(outcome)")
                continue
            }
            XCTAssertEqual(
                snapshot.closedBars.count,
                RepositoryKlineMapping.requiredClosedBarCount,
                "\(security.id) fixture must supply the closed analysis window"
            )
        }
#endif
    }

    // MARK: - Confirmation persistence

    func testOutboundConfirmationPersistsInUserDefaults() {
        let suite = UserDefaults(suiteName: "fa06-\(UUID().uuidString)")!
        XCTAssertFalse(AgentOutboundConfirmationStore.hasConfirmed(defaults: suite))
        AgentOutboundConfirmationStore.markConfirmed(defaults: suite)
        XCTAssertTrue(AgentOutboundConfirmationStore.hasConfirmed(defaults: suite))
        AgentOutboundConfirmationStore.reset(defaults: suite)
        XCTAssertFalse(AgentOutboundConfirmationStore.hasConfirmed(defaults: suite))
    }

    func testOutboundPartialReasonUsesTypedEnglishCatalogPresentation() {
        let reason = AgentOutboundPayloadNoSendReason.insufficientSample
        let english = AgentOutboundPayloadPresentation.noSendReason(
            reason,
            locale: Locale(identifier: "en")
        )

        XCTAssertEqual(
            english,
            "No model request will be sent / insufficient sample"
        )
        XCTAssertFalse(english.contains("本次不会发送模型请求"))
        XCTAssertNotEqual(reason, .technical(.unknown))
    }

    func testOutboundTechnicalKlineReasonsStayTypedAndLocalizeAtViewBoundary() {
        let cases: [(AgentOutboundPayloadTechnicalFailure, String, String)] = [
            (.network, "The network request could not be completed", "网络请求未能完成"),
            (.decode, "Refresh failed: response could not be parsed", "刷新失败：响应无法解析"),
            (.empty, "No usable daily candles", "没有可用 K 线"),
            (.unsupported, "The current data source does not support the required daily candles", "当前数据源不支持所需日 K 数据"),
            (.allSources, "Load failed", "加载失败"),
            (.cancelled, "Analysis cancelled", "分析已取消"),
        ]

        for (failure, englishExpected, chineseExpected) in cases {
            let reason = AgentOutboundPayloadNoSendReason.technical(failure)
            XCTAssertEqual(
                AgentOutboundPayloadPresentation.noSendReason(reason, locale: Locale(identifier: "en")),
                englishExpected,
                failure.rawValue
            )
            XCTAssertEqual(
                AgentOutboundPayloadPresentation.noSendReason(reason, locale: Locale(identifier: "zh-Hans")),
                chineseExpected,
                failure.rawValue
            )
            XCTAssertNotEqual(reason, .technical(.unknown))
        }
    }

    // MARK: - Valid two-stage path

    func testValidStageResponsesCompleteInOrder() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON(), chunks: ["等", "待结构"]),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(result.outcome.errorMessage, nil)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertEqual(result.eventNames, [
            "runCreated", "stage1Started", "stage1Done", "stage2Started", "stage2Done", "recordSaved",
        ])
        XCTAssertEqual(result.outcome.stage1?["gate_result"].stringValue, "proceed")
        XCTAssertNotNil(result.outcome.stage2?["decision"].objectValue)
        XCTAssertEqual(result.stage2Tokens.joined(), "等待结构")
    }

    // MARK: - Retry contract

    func testMissingRequiredKeysRetryIncludesImmutableListAndRespectsCap() async throws {
        try await assertContractRetry(
            firstContent: compactJSON(["cycle_position": "normal_channel"]),
            expectedCategoryHint: "缺少必填字段",
            expectedCategory: "b",
            assertMissingRequiredKeys: true
        )
    }

    func testJSONSyntaxErrorRetryIncludesImmutableListAndRespectsCap() async throws {
        try await assertContractRetry(
            firstContent: "{\"cycle_position\":",
            expectedCategoryHint: "JSON 语法错误",
            expectedCategory: "a"
        )
    }

    func testBodyWithoutJSONRetryIncludesImmutableListAndRespectsCap() async throws {
        try await assertContractRetry(
            firstContent: "this is not a json object",
            expectedCategoryHint: "未输出 JSON",
            expectedCategory: "d"
        )
    }

    func testRetriesDoNotExceedRetryMax() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: "not-json"),
            AgentScriptedLLMReply(content: "not-json"),
            AgentScriptedLLMReply(content: "not-json"),
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(client.callCount, 3)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "failed")
        XCTAssertNotEqual(result.outcome.terminalStatus?.rawValue, "cancelled")
        XCTAssertTrue(result.eventNames.contains("stage1Retry"))
        XCTAssertFalse(result.eventNames.contains("stage2Started"))
    }

    // MARK: - Quota is not retried

    func testQuotaCategoryTextDoesNotRetry() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: "insufficient quota please recharge"),
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(client.callCount, 1)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "failed")
        XCTAssertFalse(result.eventNames.contains("stage1Retry"))
        XCTAssertFalse(result.eventNames.contains("stage2Started"))
    }

    func testQuotaExhaustedErrorDoesNotRetry() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(error: .quotaExhausted("积分已用完")),
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(client.callCount, 1)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "failed")
        XCTAssertFalse(result.eventNames.contains("stage1Retry"))
        XCTAssertEqual(result.outcome.errorMessage?.contains("额度耗尽"), true)
        XCTAssertNotEqual(result.outcome.terminalStatus?.rawValue, "cancelled")
    }

    // MARK: - Program authority

    func testProgramDirectionOverwritesConflictingModelDirection() async throws {
        let snapshot = try eligibleSnapshot()
        let frame = snapshot.asKlineFrame()
        let (programDirection, _) = DecisionNodes.judgeDirection(frame)
        let conflicting = programDirection == "bullish" ? "bearish" : "bullish"
        XCTAssertNotEqual(programDirection, conflicting)

        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON(direction: conflicting)),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(result.outcome.stage1?["direction"].stringValue, programDirection)
        XCTAssertNotEqual(result.outcome.stage1?["direction"].stringValue, conflicting)
    }

    func testGeometryTableOverwritesConflictingBarType() async throws {
        let snapshot = try eligibleSnapshot()
        let frame = snapshot.asKlineFrame()
        let programType = try XCTUnwrap(
            KlineFeatures.computeKlineGeometryFeatures(frame).first { $0.seq == 1 }?.barType
        )
        let conflicting = programType == "other" ? "trend_bar" : "other"

        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON(barType: conflicting)),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        let summary = try XCTUnwrap(result.outcome.stage1?["bar_by_bar_summary"].arrayValue)
        let k1 = try XCTUnwrap(summary.first { $0["bar"].stringValue == "K1" })
        XCTAssertEqual(k1["bar_type"].stringValue, programType)
        XCTAssertNotEqual(k1["bar_type"].stringValue, conflicting)
    }

    func testPositionSizeAndWinRateFieldsAreStripped() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON(includeProhibitedFields: true)),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        let decision = try XCTUnwrap(result.outcome.stage2?["decision"].objectValue)
        XCTAssertNil(decision["quantity"])
        XCTAssertNil(decision["position_size"])
        XCTAssertNil(decision["estimated_win_rate"])
        XCTAssertNil(decision["estimated_win_rate_reasoning"])
    }

    func testDisagreeingBreakoutEntryIsRecomputedAndRecorded() async throws {
        let snapshot = try eligibleSnapshot()
        let frame = snapshot.asKlineFrame()
        let tick = try XCTUnwrap(MarketFeatures.inferPriceTick(frame))
        let k1 = try XCTUnwrap(frame.bars.first { $0.seq == 1 })
        let expectedEntry = ((k1.high + tick) / tick).rounded() * tick
        let expectedStored = (expectedEntry * 1e10).rounded() / 1e10
        let wrongEntry = 1.23

        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2BreakoutJSON(
                entry: wrongEntry,
                stop: expectedStored - 1,
                takeProfit: expectedStored + 1
            )),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        let rewritten = try XCTUnwrap(result.outcome.stage2?["decision"]["entry_price"].doubleValue)
        XCTAssertEqual(rewritten, expectedStored, accuracy: 1e-8)
        XCTAssertNotEqual(rewritten, 1.23, accuracy: 1e-8)

        let recordURL = try XCTUnwrap(result.outcome.recordURL)
        let trace = try JSONValue.parse(String(contentsOf: recordURL, encoding: .utf8))
        let stored = try XCTUnwrap(
            trace["stages"]["stage2"]["normalized_output"]["decision"]["entry_price"].doubleValue
        )
        XCTAssertEqual(stored, expectedStored, accuracy: 1e-8)
        XCTAssertNotEqual(stored, 1.23, accuracy: 1e-8)

        let roundRaw = result.rounds
            .filter { $0.stage == .stage2 }
            .map(\.rawResponse)
        let attemptRaws = (trace["stages"]["stage2"]["attempts"].arrayValue ?? []).compactMap {
            $0["raw_response"]["content"].stringValue
        }
        let aliasRaw = trace["stage2_response"]["content"].stringValue
        let modelOriginals = roundRaw + attemptRaws + [aliasRaw].compactMap { $0 }
        XCTAssertTrue(
            modelOriginals.contains { $0.contains("1.23") },
            "stage2 model original must retain 1.23 in rounds or Analysis Trace raw: \(modelOriginals)"
        )
    }

    // MARK: - Cancellation and HTTPS

    func testCancelledTokenDoesNotBecomeGenericFailure() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        let cancel = CancelToken()
        cancel.cancel()
        let result = await submit(snapshot: snapshot, client: client, cancel: cancel)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "cancelled")
        XCTAssertEqual(result.outcome.errorMessage, "已取消")
        XCTAssertNotEqual(result.outcome.terminalStatus?.rawValue, "failed")
        XCTAssertEqual(client.callCount, 0)
    }

    func testAuthorizedClientRejectsHTTPWithoutSending() async throws {
        let client = AgentAuthorizedStreamingClient(providerKind: .deepseek)
        var provider = ProviderSettings()
        provider.model = "replay-model"
        provider.baseURL = "http://example.com"
        provider.apiKey = ""
        let cancel = CancelToken()
        do {
            _ = try await client.streamChat(
                messages: [ChatMessage(role: "user", content: "hi")],
                provider: provider,
                cancel: cancel,
                onReasoning: { _ in },
                onContent: { _ in }
            )
            XCTFail("HTTP base URL must not be sent")
        } catch let error as LLMError {
            guard case .badURL = error else {
                XCTFail("expected badURL, got \(error)")
                return
            }
        }
    }

    func testCoreSettingsUsedForSubmitKeepAPIKeyEmpty() {
        let storeSettings = AgentNonSecretSettings.productDefault
        var core = AgentCoreSettings()
        core.provider.model = storeSettings.model
        core.provider.baseURL = storeSettings.baseURL
        core.provider.contextWindow = storeSettings.contextWindow
        core.general.decisionStance = storeSettings.decisionStance
        XCTAssertEqual(core.general.decisionStance.rawValue, "conservative")
        XCTAssertEqual(core.provider.apiKey, "")
        XCTAssertNotEqual(core.general.decisionStance.rawValue, DecisionStance.balanced.rawValue)
    }

    // MARK: - No-Plan sources

    func testNoPlanSourceTitleFormatsEnglishMachineCode() {
        let title = AgentNoPlanPresentation.sourceTitle(
            .stage2Safety,
            machineCode: AgentNoPlanMachineCode.stage2Safety.rawValue,
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(title, "Source: Stage-2 safety gate · Code: agent.source.stage2-safety")
    }

    func testStage1WaitNeverCallsStage2Client() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON(gateResult: "wait")),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(client.callCount, 1)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(result.outcome.noPlanSource, .programGate)
        XCTAssertEqual(result.outcome.noPlanSource?.rawValue, "program_gate")
        XCTAssertTrue(result.outcome.gateShortcircuited)
        XCTAssertFalse(result.outcome.hasReferenceTradingPlan)
        XCTAssertFalse(result.eventNames.contains("stage2Retry"))
        XCTAssertNotNil(result.outcome.stage1)
        guard case .noPlan(let card, _)? = conclusion(of: result.outcome) else {
            return XCTFail("stage-one wait must project a No-Plan conclusion")
        }
        XCTAssertEqual(card.productSource, .stage1Gate)
        XCTAssertEqual(card.machineCode, AgentNoPlanMachineCode.stage1Gate.rawValue)
        XCTAssertNotNil(AgentOutcomeProjection.diagnosis(from: result.outcome))
    }

    func testNoPlanUserCopyNeverRendersNoPlanSourceRawTokens() {
        let cases: [(NoPlanSource, AgentNoPlanSemanticModel)] = [
            (.programGate, .init(productSource: .stage1Gate, machineCode: AgentNoPlanMachineCode.stage1Gate.rawValue, detail: .stage1Gate)),
            (.analysisConflict, .init(productSource: .analysisConflict, machineCode: AgentNoPlanMachineCode.analysisConflict.rawValue, detail: .analysisConflict)),
            (.immediateOpportunity, .init(productSource: .stage2Safety, machineCode: AgentNoPlanMachineCode.stage2Safety.rawValue, detail: .safetyVeto)),
            (.programGate, .init(productSource: .stage2Safety, machineCode: AgentNoPlanMachineCode.stage2Safety.rawValue, detail: .immediateOpportunity)),
            (.analysisConflict, .init(productSource: .analysisConflict, machineCode: AgentNoPlanMachineCode.inconsistency.rawValue, detail: .analysisConflict)),
        ]

        for (source, model) in cases {
            let sourceTitle = AgentNoPlanPresentation.sourceTitle(model.productSource)
            let explanation = AgentNoPlanPresentation.explanation(model.detail)
            let accessibility = AgentNoPlanPresentation.accessibilityLabel(for: model)
            XCTAssertFalse(sourceTitle.contains(source.rawValue))
            XCTAssertFalse(explanation.contains(source.rawValue))
            XCTAssertFalse(accessibility.contains(source.rawValue))
            XCTAssertTrue(accessibility.contains(model.machineCode))
        }
    }

    // MARK: - Stage 2 structured result

    private func sealedPlanOutcome() throws -> AnalysisOutcome {
        var outcome = AnalysisOutcome()
        outcome.terminalStatus = .succeeded
        outcome.hasReferenceTradingPlan = true
        outcome.referencePlan = ReferenceTradingPlan(
            orderType: .limit,
            direction: .long,
            entry: 11.234,
            stop: 10.789,
            takeProfit1: 12.345,
            takeProfit2: 13.456
        )
        outcome.stage2 = try JSONValue.parse("""
        {"decision":{
          "reasoning":"突破最近高点。",
          "risk_assessment":"按依据棒重算",
          "diagnosis_confidence":0.55,
          "diagnosis_confidence_reasoning":"通道完好。",
          "trade_confidence":0.4,
          "trade_confidence_reasoning":"等待突破。",
          "key_factors":["高点","  "],
          "watch_points":["失效"]
        },"terminal":{"outcome":"trade"}}
        """)
        return outcome
    }

    func testStage2ResultProjectsSealedPlanAndNarrativeInsteadOfRawJSON() throws {
        let outcome = try sealedPlanOutcome()
        let result = try XCTUnwrap(conclusionResult(of: outcome))

        XCTAssertEqual(result.direction, .long)
        XCTAssertEqual(result.orderType, .limit)
        XCTAssertEqual(result.prices.map(\.kind), [.entry, .stopLoss, .takeProfit1, .takeProfit2])
        XCTAssertEqual(result.prices.map(\.value), [11.234, 10.789, 12.345, 13.456])
        XCTAssertEqual(result.confidences.map(\.kind), [.diagnosis, .trade])
        XCTAssertEqual(result.confidences.map(\.value), [0.55, 0.4])
        XCTAssertEqual(result.confidences.first?.reasoning, "通道完好。")
        XCTAssertEqual(result.reasoning, "突破最近高点。")
        XCTAssertEqual(result.riskAssessment, "按依据棒重算")
        // Blank list entries are dropped rather than rendered as empty chips.
        XCTAssertEqual(result.keyFactors, ["高点"])
        XCTAssertEqual(result.watchPoints, ["失效"])
    }

    func testStage2ResultCardCopyNeverContainsRawJSONPunctuation() throws {
        let outcome = try sealedPlanOutcome()
        let result = try XCTUnwrap(conclusionResult(of: outcome))
        let spoken = AgentAnalysisResultPresentation.accessibilityLabel(
            for: result, market: .sz, locale: Locale(identifier: "en")
        )

        for token in ["{", "}", "\"", "entry_price", "diagnosis_confidence", "next_bar_prediction"] {
            XCTAssertFalse(spoken.contains(token), "Result copy must not leak raw JSON: \(token)")
        }
        XCTAssertTrue(spoken.contains("Long"))
        XCTAssertTrue(spoken.contains("Limit order"))
        // Prices are rendered through the shared Format path at market decimals.
        XCTAssertTrue(spoken.contains("11.23"), spoken)
    }

    func testStage2ResultIsAbsentWithoutASealedRun() throws {
        var failed = try sealedPlanOutcome()
        failed.terminalStatus = .failed
        XCTAssertNil(conclusion(of: failed))

        var errored = try sealedPlanOutcome()
        errored.errorMessage = "HTTP 500"
        XCTAssertNil(conclusion(of: errored))

        XCTAssertNil(conclusion(of: AnalysisOutcome()))
    }

    func testStage2ResultKeepsNarrativeWhenNoPlanSurvivedTheSafetyGate() throws {
        var outcome = try sealedPlanOutcome()
        outcome.referencePlan = nil
        let result = try XCTUnwrap(conclusionResult(of: outcome))

        XCTAssertNil(result.direction)
        XCTAssertNil(result.orderType)
        XCTAssertTrue(result.prices.isEmpty, "A vetoed plan must not surface prices")
        XCTAssertEqual(result.reasoning, "突破最近高点。")
    }

    func testPlanAndDiagnosisDirectionsUseTheConfiguredGainLossRouting() {
        // Long/bullish share the gain role, short/bearish the loss role, so the
        // agent never contradicts the colour meaning used by quotes.
        XCTAssertEqual(AgentAnalysisResultPresentation.directionValue(.long), 1)
        XCTAssertEqual(AgentAnalysisResultPresentation.directionValue(.short), -1)
        XCTAssertEqual(AgentStage1DiagnosisPresentation.directionValue(.bullish), 1)
        XCTAssertEqual(AgentStage1DiagnosisPresentation.directionValue(.bearish), -1)
        // Neutral and unknown stay flat instead of inventing a side.
        XCTAssertNil(AgentStage1DiagnosisPresentation.directionValue(.neutral))
        XCTAssertNil(AgentStage1DiagnosisPresentation.directionValue(.unknown))

        for convention in GainLossConvention.allCases {
            XCTAssertEqual(
                convention.role(for: AgentAnalysisResultPresentation.directionValue(.long)),
                convention.role(for: AgentStage1DiagnosisPresentation.directionValue(.bullish))
            )
            XCTAssertNotEqual(
                convention.role(for: AgentAnalysisResultPresentation.directionValue(.long)),
                convention.role(for: AgentAnalysisResultPresentation.directionValue(.short))
            )
        }
    }

    func testTechnicalModelFailureUsesFailurePipelineInsteadOfNoPlanCard() throws {
        let rawMessages = [
            "HTTP 500: provider-secret-body",
            "字段值/一致性错误：entry_price cycle_position program_gate",
        ]

        for raw in rawMessages {
            var outcome = AnalysisOutcome()
            outcome.terminalStatus = .failed
            outcome.noPlanSource = .terminalFailure
            outcome.errorMessage = raw

            XCTAssertNil(conclusion(of: outcome))
            let failure = AgentAnalysisFailure.model(raw, boundary: .stage2)
            XCTAssertEqual(failure.recovery, .retry(.stage2))
            XCTAssertFalse(AgentAnalysisPipelinePresentation.failureAccessibilityLabel(failure).contains(raw))
            XCTAssertFalse(AgentAnalysisPipelinePresentation.failureAccessibilityLabel(failure).contains("provider-secret-body"))
        }

        var failedGateOutcome = AnalysisOutcome()
        failedGateOutcome.terminalStatus = .failed
        failedGateOutcome.noPlanSource = .programGate
        failedGateOutcome.errorMessage = "字段值/一致性错误：stage2"
        XCTAssertNil(conclusion(of: failedGateOutcome))

        var successfulTerminalFailure = AnalysisOutcome()
        successfulTerminalFailure.terminalStatus = .succeeded
        successfulTerminalFailure.noPlanSource = .terminalFailure
        successfulTerminalFailure.errorMessage = "HTTP 503: provider-secret-body"
        XCTAssertNil(conclusion(of: successfulTerminalFailure))

        // Technical routing sources have no No-Plan product surface at all:
        // even on a clean successful outcome they project a badgeless,
        // contentless branch, which is why `AgentNoPlanProductSource` never
        // models them.
        for technical: NoPlanSource in [.dataQuality, .terminalFailure] {
            var cleanTechnicalOutcome = AnalysisOutcome()
            cleanTechnicalOutcome.terminalStatus = .succeeded
            cleanTechnicalOutcome.noPlanSource = technical
            guard case .referencePlan(let result, let showsBadge)? = conclusion(of: cleanTechnicalOutcome) else {
                return XCTFail("technical source \(technical) must not project a No-Plan card")
            }
            XCTAssertNil(result)
            XCTAssertFalse(showsBadge)
        }

        // `.modelResult` is an explicit model conclusion, not a No-Plan card;
        // it keeps the conclusion badge instead.
        var modelConclusion = AnalysisOutcome()
        modelConclusion.terminalStatus = .succeeded
        modelConclusion.noPlanSource = .modelResult
        guard case .referencePlan(_, let showsBadge)? = conclusion(of: modelConclusion) else {
            return XCTFail("an explicit model conclusion must stay out of the No-Plan branch")
        }
        XCTAssertTrue(showsBadge)
    }

    func testStage1UnknownNeverCallsStage2Client() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON(gateResult: "unknown")),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(client.callCount, 1)
        XCTAssertEqual(result.outcome.noPlanSource, .programGate)
        XCTAssertTrue(result.outcome.gateShortcircuited)
        guard case .noPlan(let card, _)? = conclusion(of: result.outcome) else {
            return XCTFail("stage-one unknown must project a No-Plan conclusion")
        }
        XCTAssertEqual(card.productSource, .stage1Gate)
    }

    func testStage2SafetyGateProducesNoPlanFromGeometryVeto() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: invalidGeometryStage2JSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(client.callCount, 2)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(result.outcome.noPlanSource, .analysisConflict)
        XCTAssertEqual(result.outcome.noPlanSource?.rawValue, "analysis_conflict")
        XCTAssertFalse(result.outcome.hasReferenceTradingPlan)
        XCTAssertNotNil(result.outcome.analysisConflict)
        guard case .noPlan(let card, let narrative)? = conclusion(of: result.outcome) else {
            return XCTFail("a geometry veto must project a No-Plan conclusion")
        }
        XCTAssertEqual(card.productSource, .analysisConflict)
        XCTAssertEqual(card.machineCode, AgentNoPlanMachineCode.analysisConflict.rawValue)
        XCTAssertEqual(card.detail, .analysisConflict)
        let explanation = AgentNoPlanPresentation.explanation(card.detail, locale: Locale(identifier: "en"))
        XCTAssertFalse(explanation.localizedCaseInsensitiveContains("stage-2 safety gate"), explanation)
        XCTAssertNotNil(AgentOutcomeProjection.diagnosis(from: result.outcome))
        // The vetoed narrative still renders beside the card; the safety gate
        // prefixes its own notice onto the model reasoning.
        XCTAssertEqual(
            narrative?.reasoning?.hasSuffix("几何不成立。"), true,
            "the vetoed narrative must stay readable beside the card: \(narrative?.reasoning ?? "nil")"
        )
    }

    func testStageOneAndStageTwoNoPlanSourcesRemainDistinct() async throws {
        let wait = await submit(
            snapshot: try eligibleSnapshot(),
            client: AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON(gateResult: "wait")),
            ])
        )
        guard case .noPlan(let waitCard, _)? = conclusion(of: wait.outcome) else {
            return XCTFail("stage-one wait must project a No-Plan conclusion")
        }

        let safety = await submit(
            snapshot: try eligibleSnapshot(),
            client: AgentReplayStreamingClient(replies: [
                AgentScriptedLLMReply(content: validStage1JSON()),
                AgentScriptedLLMReply(content: invalidGeometryStage2JSON()),
            ])
        )
        guard case .noPlan(let safetyCard, _)? = conclusion(of: safety.outcome) else {
            return XCTFail("a geometry veto must project a No-Plan conclusion")
        }

        XCTAssertEqual(waitCard.productSource, .stage1Gate)
        XCTAssertEqual(safetyCard.productSource, .analysisConflict)
        XCTAssertNotEqual(waitCard.machineCode, safetyCard.machineCode)
        XCTAssertNotEqual(waitCard.productSource, safetyCard.productSource)
    }

    func testModelNoOrderRemainsConclusionNotNoPlanCard() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(result.outcome.noPlanSource, .modelResult)
        let conclusion = try XCTUnwrap(self.conclusion(of: result.outcome))
        guard case .referencePlan(let resultCard, let showsBadge) = conclusion else {
            return XCTFail("an explicit model no-order must stay out of the No-Plan branch")
        }
        XCTAssertNil(resultCard?.direction, "a no-order carries no plan half")
        XCTAssertEqual(resultCard?.reasoning, "等待更清晰的结构。")
        XCTAssertTrue(showsBadge)
        XCTAssertNotNil(AgentOutcomeProjection.diagnosis(from: result.outcome))
    }

    func testPlanWithoutTradeTerminalIsInconsistent() throws {
        var outcome = AnalysisOutcome()
        outcome.terminalStatus = .succeeded
        outcome.hasReferenceTradingPlan = true
        outcome.referencePlan = ReferenceTradingPlan(
            orderType: .limit,
            direction: .long,
            entry: 10,
            stop: 9,
            takeProfit1: 12
        )
        outcome.stage2 = .object([
            "terminal": .object(["outcome": .string("wait")]),
        ])
        let conclusion = try XCTUnwrap(self.conclusion(of: outcome))
        guard case .noPlan(let card, let planHalf) = conclusion else {
            return XCTFail("an inconsistent plan must project the No-Plan branch")
        }
        XCTAssertEqual(card.machineCode, AgentNoPlanMachineCode.inconsistency.rawValue)
        XCTAssertEqual(card.detail, .analysisConflict)
        XCTAssertEqual(planHalf?.direction, .long, "the readable plan half still renders beside the card")
    }

    func testEntryRewriteDiffIsVisibleFromRawVersusNormalized() async throws {
        let snapshot = try eligibleSnapshot()
        let frame = snapshot.asKlineFrame()
        let tick = try XCTUnwrap(MarketFeatures.inferPriceTick(frame))
        let k1 = try XCTUnwrap(frame.bars.first { $0.seq == 1 })
        let expectedEntry = ((k1.high + tick) / tick).rounded() * tick
        let expectedStored = (expectedEntry * 1e10).rounded() / 1e10

        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2BreakoutJSON(
                entry: 1.23,
                stop: expectedStored - 1,
                takeProfit: expectedStored + 1
            )),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        let raw = try XCTUnwrap(result.rounds.last { $0.stage == .stage2 }?.rawResponse)
        let rewrites = AgentOutcomeProjection.rewrites(stage2Raw: raw, outcome: result.outcome)
        let entry = try XCTUnwrap(rewrites.first { $0.field == .entryPrice })
        XCTAssertTrue(entry.before.contains("1.23"), entry.before)
        XCTAssertFalse(entry.after.contains("1.23"), entry.after)
        XCTAssertEqual(entry.reason, .entryBasisExtreme)
    }

#if DEBUG
    func testAgentFixtureQualityOutcomeIsTechnicalFailureForEmptySymbol() {
        let security = SecurityID(market: .sz, code: "000002")
        XCTAssertTrue(AgentUITestFixtures.isDataQualityNoPlanSecurity(security))
        guard let outcome = AgentUITestFixtures.qualityOutcome(for: security) else {
            return XCTFail("fixture missing for \(security.id)")
        }
        guard case .failed(.noUsableBars(_, _, let issues, _)) = outcome else {
            return XCTFail("expected technical failure fixture for \(security.id), got \(outcome)")
        }
        XCTAssertEqual(issues.map(\.code), [.emptyBars])
        XCTAssertEqual(issues.map(\.code.rawValue), ["empty_bars"])
    }
#endif

    // MARK: - Conclusion projection

    /// Projects a sealed outcome through the single conclusion function; the
    /// closed bar count plays no role in the decision branches.
    private func conclusion(of outcome: AnalysisOutcome) -> AgentAnalysisConclusion? {
        AgentOutcomeProjection.conclusion(of: .finished(closedBarCount: 40, outcome: outcome))
    }

    /// The structured result card carried by a reference-plan conclusion.
    private func conclusionResult(of outcome: AnalysisOutcome) -> AgentAnalysisResultModel? {
        guard case .referencePlan(let result, _)? = conclusion(of: outcome) else {
            XCTFail("outcome must project a reference-plan conclusion")
            return nil
        }
        return result
    }

    func testConclusionBranchStageOneGateWaitOrUnknownIsNoPlanWithoutASealedPlan() throws {
        var outcome = AnalysisOutcome()
        outcome.terminalStatus = .succeeded
        outcome.noPlanSource = .programGate
        outcome.gateShortcircuited = true
        outcome.stage1 = try JSONValue.parse(validStage1JSON())

        guard case .noPlan(let card, let result) = try XCTUnwrap(conclusion(of: outcome)) else {
            return XCTFail("a stage-one gate short-circuit must project the No-Plan branch")
        }
        XCTAssertEqual(card.productSource, .stage1Gate)
        XCTAssertEqual(card.machineCode, AgentNoPlanMachineCode.stage1Gate.rawValue)
        XCTAssertEqual(card.detail, .stage1Gate)
        XCTAssertNil(result, "a gate short-circuit never seals a plan half beside the card")
    }

    func testConclusionBranchSafetyGateVetoKeepsNarrativeBesideTheNoPlanCard() throws {
        var outcome = AnalysisOutcome()
        outcome.terminalStatus = .succeeded
        outcome.noPlanSource = .analysisConflict
        outcome.stage2 = try JSONValue.parse(invalidGeometryStage2JSON())

        guard case .noPlan(let card, let result) = try XCTUnwrap(conclusion(of: outcome)) else {
            return XCTFail("a safety-gate veto must project the No-Plan branch")
        }
        XCTAssertEqual(card.productSource, .analysisConflict)
        XCTAssertEqual(card.machineCode, AgentNoPlanMachineCode.analysisConflict.rawValue)
        XCTAssertEqual(result?.reasoning, "几何不成立。", "the vetoed narrative still renders beside the card")
        XCTAssertNil(result?.direction, "a vetoed plan must not surface plan prices")
    }

    func testConclusionBranchSealedPlanIsReferencePlanWithBadge() throws {
        let conclusion = try XCTUnwrap(self.conclusion(of: sealedPlanOutcome()))
        guard case .referencePlan(let result, let showsBadge) = conclusion else {
            return XCTFail("a sealed plan must project the reference-plan branch")
        }
        XCTAssertEqual(result?.direction, .long)
        XCTAssertEqual(result?.prices.count, 4)
        XCTAssertEqual(result?.reasoning, "突破最近高点。")
        XCTAssertTrue(showsBadge)
    }

    func testConclusionBranchModelNoOrderIsBadgedConclusionWithoutPlanHalf() throws {
        var outcome = AnalysisOutcome()
        outcome.terminalStatus = .succeeded
        outcome.noPlanSource = .modelResult
        outcome.stage2 = try JSONValue.parse(validStage2NoOrderJSON())

        let conclusion = try XCTUnwrap(self.conclusion(of: outcome))
        guard case .referencePlan(let result, let showsBadge) = conclusion else {
            return XCTFail("an explicit model no-order is a successful conclusion, not a No-Plan")
        }
        XCTAssertNil(result?.direction, "no plan half accompanies an explicit no-order")
        XCTAssertEqual(result?.reasoning, "等待更清晰的结构。")
        XCTAssertTrue(showsBadge)
    }

    func testConclusionBranchInconsistentPlanIsNoPlanConflictWithPlanBeside() throws {
        var outcome = AnalysisOutcome()
        outcome.terminalStatus = .succeeded
        outcome.hasReferenceTradingPlan = true
        outcome.referencePlan = ReferenceTradingPlan(
            orderType: .limit,
            direction: .long,
            entry: 10,
            stop: 9,
            takeProfit1: 12
        )
        outcome.stage2 = .object([
            "terminal": .object(["outcome": .string("wait")]),
            "decision": .object(["reasoning": .string("等待更清晰的结构。")]),
        ])

        let conclusion = try XCTUnwrap(self.conclusion(of: outcome))
        guard case .noPlan(let card, let result) = conclusion else {
            return XCTFail("a plan without a trade terminal must project the No-Plan branch")
        }
        XCTAssertEqual(card.machineCode, AgentNoPlanMachineCode.inconsistency.rawValue)
        XCTAssertEqual(result?.direction, .long, "the readable plan half still renders beside the card")
    }

    func testConclusionBranchLocalCompletionCarriesClosedBarCount() throws {
        let conclusion = AgentOutcomeProjection.conclusion(
            of: .locallyCompleted(closedBarCount: 12, snapshot: try eligibleSnapshot())
        )
        XCTAssertEqual(conclusion, .locallyCompleted(closedBarCount: 12))
    }

    func testConclusionIsAbsentForUnsealedRunsAndTechnicalSourcesStayInvisible() throws {
        var failed = try sealedPlanOutcome()
        failed.terminalStatus = .failed
        XCTAssertNil(conclusion(of: failed))

        var errored = try sealedPlanOutcome()
        errored.errorMessage = "HTTP 500"
        XCTAssertNil(conclusion(of: errored))

        var cancelled = AnalysisOutcome()
        cancelled.terminalStatus = .cancelled
        XCTAssertNil(conclusion(of: cancelled))

        XCTAssertNil(AgentOutcomeProjection.conclusion(of: .failed(.cancellation)))
        XCTAssertNil(AgentOutcomeProjection.conclusion(of: .cancelled))

        // Technical routing sources keep a clean successful outcome visible as
        // a badgeless, contentless reference-plan branch — never a No-Plan card.
        for technical: NoPlanSource in [.dataQuality, .terminalFailure] {
            var technicalOutcome = AnalysisOutcome()
            technicalOutcome.terminalStatus = .succeeded
            technicalOutcome.noPlanSource = technical
            let conclusion = try XCTUnwrap(self.conclusion(of: technicalOutcome), "\(technical)")
            guard case .referencePlan(let result, let showsBadge) = conclusion else {
                return XCTFail("technical source \(technical) must not project a No-Plan card")
            }
            XCTAssertNil(result)
            XCTAssertFalse(showsBadge)
        }
    }

    // MARK: - Helpers

    private struct SubmitResult: Sendable {
        var outcome: AnalysisOutcome
        var eventNames: [String]
        var stage2Tokens: [String]
        var rounds: [AnalysisRound]
    }

    private final class SubmitCapture: Sendable {
        private struct State: Sendable {
            var eventNames: [String] = []
            var stage2Tokens: [String] = []
            var rounds: [AnalysisRound] = []
        }

        private let state = OSAllocatedUnfairLock(initialState: State())

        func appendEvent(_ name: String) {
            state.withLock { $0.eventNames.append(name) }
        }

        func appendStageTwoToken(_ chunk: String) {
            state.withLock { $0.stage2Tokens.append(chunk) }
        }

        func appendRound(_ round: AnalysisRound) {
            state.withLock { $0.rounds.append(round) }
        }

        func result(outcome: AnalysisOutcome) -> SubmitResult {
            state.withLock { state in
                SubmitResult(
                    outcome: outcome,
                    eventNames: state.eventNames,
                    stage2Tokens: state.stage2Tokens,
                    rounds: state.rounds
                )
            }
        }
    }

    private func assertContractRetry(
        firstContent: String,
        expectedCategoryHint: String,
        expectedCategory: String,
        assertMissingRequiredKeys: Bool = false
    ) async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: firstContent),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let result = await submit(snapshot: snapshot, client: client)
        XCTAssertEqual(result.outcome.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(client.callCount, 3)
        XCTAssertTrue(result.eventNames.contains("stage1Retry"))
        let retryUsers = client.recordedUserTexts(at: 1)
        let feedback = try XCTUnwrap(retryUsers.last)
        XCTAssertTrue(feedback.contains("禁改清单"), feedback)
        XCTAssertTrue(feedback.contains(expectedCategoryHint), feedback)
        XCTAssertTrue(feedback.contains("category=\(expectedCategory)"), feedback)
        if assertMissingRequiredKeys {
            guard case .failure(let failure) = Validator.validate(
                stage: .stage1,
                rawText: firstContent,
                frame: snapshot.asKlineFrame()
            ) else {
                XCTFail("missing-key fixture must fail validation")
                return
            }
            XCTAssertEqual(failure.category, "b")
            XCTAssertFalse(failure.missingFields.isEmpty)
            XCTAssertTrue(feedback.contains("缺失字段"), feedback)
            for key in failure.missingFields {
                XCTAssertTrue(
                    Validator.stage1RequiredKeys.contains(key),
                    "unexpected missing field \(key)"
                )
                XCTAssertTrue(feedback.contains(key), "\(key) missing from feedback: \(feedback)")
            }
        }
    }

    private func submit(
        snapshot: AnalysisSnapshot,
        client: AgentReplayStreamingClient,
        cancel: CancelToken = CancelToken()
    ) async -> SubmitResult {
        let capture = SubmitCapture()
        let callbacks = StreamCallbacks(
            onEvent: { event in
                capture.appendEvent(Self.name(of: event))
            },
            onContentToken: { stage, chunk in
                guard stage == .stage2 else { return }
                capture.appendStageTwoToken(chunk)
            },
            onRoundRecorded: { round in
                capture.appendRound(round)
            }
        )
        let orchestrator = TwoStageOrchestrator(client: client, traceDirectory: traceDirectory)
        let outcome = await orchestrator.submit(
            snapshot: snapshot,
            settings: coreSettings(),
            cancel: cancel,
            callbacks: callbacks
        )
        return capture.result(outcome: outcome)
    }

    private static func name(of event: OrchestratorEvent) -> String {
        switch event {
        case .insufficientData: return "insufficientData"
        case .stage1Started: return "stage1Started"
        case .stage1Retry: return "stage1Retry"
        case .stage1Failed: return "stage1Failed"
        case .stage1Done: return "stage1Done"
        case .stage2Started: return "stage2Started"
        case .stage2Retry: return "stage2Retry"
        case .stage2Failed: return "stage2Failed"
        case .stage2Done: return "stage2Done"
        case .recordSaved: return "recordSaved"
        case .cancelled: return "cancelled"
        case .runCreated: return "runCreated"
        }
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

    private func eligibleSnapshot() throws -> AnalysisSnapshot {
        let window = try closedWindow(for: shenzhen)
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: shenzhen,
            dataSourceKind: .automatic,
            repositoryName: "orchestration-repository",
            repositoryCacheIdentity: "orchestration-repository"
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

    private func validStage1JSON(
        direction: String = "bearish",
        barType: String = "other",
        gateResult: String = "proceed"
    ) -> String {
        compactJSON([
            "cycle_position": "normal_channel",
            "direction": direction,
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
                "bar_type": barType,
                "context_effect": "neutral",
                "follow_through": "pending",
                "trapped_side": "unknown",
                "reason": "fixture",
            ]],
            "gate_trace": [] as [Any],
            "gate_result": gateResult,
        ])
    }

    private func invalidGeometryStage2JSON() -> String {
        compactJSON([
            "decision": [
                "order_type": "限价单",
                "order_direction": "做多",
                "entry_price": 10,
                "stop_loss_price": 11,
                "take_profit_price": 12,
                "reasoning": "几何不成立。",
                "diagnosis_confidence": 0.55,
                "diagnosis_confidence_reasoning": "通道完好。",
                "trade_confidence": 0.4,
                "trade_confidence_reasoning": "将被否决。",
                "key_factors": ["结构"],
                "watch_points": ["失效"],
                "risk_assessment": "几何否决",
            ],
            "diagnosis_summary": [
                "cycle_position": "normal_channel",
                "direction": "bullish",
            ],
            "decision_trace": [] as [Any],
            "terminal": [
                "outcome": "trade",
                "node_id": "10.3",
                "label": "限价",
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

    private func validStage2NoOrderJSON(includeProhibitedFields: Bool = false) -> String {
        var decision: [String: Any] = [
            "order_type": "不下单",
            "reasoning": "等待更清晰的结构。",
            "diagnosis_confidence": 0.55,
            "diagnosis_confidence_reasoning": "通道未破坏。",
            "trade_confidence": 0,
            "trade_confidence_reasoning": "不下单。",
            "key_factors": ["结构"],
            "watch_points": ["突破"],
            "risk_assessment": "观望",
        ]
        if includeProhibitedFields {
            decision["quantity"] = 100
            decision["position_size"] = 0.1
            decision["estimated_win_rate"] = 0.62
            decision["estimated_win_rate_reasoning"] = "不应出现"
        }
        return compactJSON([
            "decision": decision,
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
