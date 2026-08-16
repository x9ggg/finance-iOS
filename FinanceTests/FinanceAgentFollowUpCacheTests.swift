import XCTest
@testable import Finance

final class FinanceAgentFollowUpCacheTests: XCTestCase {
    private let shenzhen = SecurityID(market: .sz, code: "000001")
    private let calendar = CompositeTradingCalendar()
    private var traceDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        traceDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fa10-followup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: traceDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let traceDirectory {
            try? FileManager.default.removeItem(at: traceDirectory)
        }
        try super.tearDownWithError()
    }

    func testIndependentRunsBothExecuteEligibleModelStages() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        var loads = 0
        var constructed = 0
        let first = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed
        )
        guard case .finished(let firstCount, let firstOutcome) = first else {
            return XCTFail("first run must finish, got \(first)")
        }
        let second = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed
        )
        guard case .finished(let secondCount, let secondOutcome) = second else {
            return XCTFail("second independent run must execute, got \(second)")
        }
        XCTAssertEqual(loads, 2)
        XCTAssertEqual(constructed, 2)
        XCTAssertEqual(client.callCount, 4)
        XCTAssertEqual(firstCount, snapshot.closedBars.count)
        XCTAssertEqual(secondCount, snapshot.closedBars.count)
        XCTAssertEqual(firstOutcome.terminalStatus?.rawValue, "succeeded")
        XCTAssertEqual(secondOutcome.terminalStatus?.rawValue, "succeeded")
    }

    func testPipelineProgressExpressesFiveStepsAndFiveStates() {
        XCTAssertEqual(
            AgentAnalysisPipelineStep.allCases.map(\.rawValue),
            ["configuration", "dailyKline", "localFeatures", "stage1", "stage2"]
        )
        XCTAssertEqual(
            Set(AgentAnalysisPipelineStepState.allCases.map(\.rawValue)),
            Set(["waiting", "inProgress", "completed", "skipped", "failed"])
        )
        var progress = AgentAnalysisPipelineProgress.fresh()
        for step in AgentAnalysisPipelineStep.allCases {
            XCTAssertEqual(progress.status(for: step).state, .waiting)
            XCTAssertNil(progress.status(for: step).detail)
        }
        let sampleFailure = AgentAnalysisFailure(
            category: .network,
            reason: .networkUnavailable,
            recovery: .retry(.stage1),
            diagnostic: nil
        )
        for state in AgentAnalysisPipelineStepState.allCases {
            progress.update(.stage1, state: state, detail: .failure(sampleFailure))
            XCTAssertEqual(progress.status(for: .stage1).state, state)
            XCTAssertEqual(progress.status(for: .stage1).detail, .failure(sampleFailure))
        }
    }

    func testPipelinePresentationUsesDistinctVisualStatusSemantics() {
        XCTAssertEqual(AgentAnalysisPipelinePresentation.statusTone(.waiting), .waiting)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.statusTone(.skipped), .skipped)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.statusTone(.inProgress), .inProgress)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.statusTone(.completed), .completed)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.statusTone(.failed), .failed)

        XCTAssertEqual(AgentAnalysisPipelinePresentation.toneColorRole(.inProgress), .blue)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.toneColorRole(.completed), .green)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.toneColorRole(.failed), .red)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.toneColorRole(.waiting), .low)
        XCTAssertEqual(AgentAnalysisPipelinePresentation.toneColorRole(.skipped), .low)
    }

    func testTypedFailureCategoriesDriveOnlyAllowedRecoveryActions() {
        let network = AgentAnalysisFailure.model("网络错误：offline", boundary: .stage1)
        let contract = AgentAnalysisFailure.model(
            "JSON 语法错误或被截断，修复后仍无法解析。",
            boundary: .stage2
        )
        let authentication = AgentAnalysisFailure.model("HTTP 401：invalid key", boundary: .stage1)
        let unrecoverable = AgentAnalysisFailure.model("provider safety refusal", boundary: .stage1)

        XCTAssertEqual(network.category, .network)
        XCTAssertEqual(network.recovery, .retry(.stage1))
        XCTAssertEqual(contract.category, .contract)
        XCTAssertEqual(contract.recovery, .retry(.stage2))
        XCTAssertEqual(authentication.category, .authentication)
        XCTAssertEqual(authentication.recovery, .settings)
        XCTAssertEqual(unrecoverable.category, .unrecoverable)
        XCTAssertEqual(unrecoverable.recovery, .none)
    }

    func testBadURLAnalysisFailureIsTypedConfigurationAndRoutesToSettings() {
        let failure = AgentAnalysisFailure.model(
            "无效的 base_url：not-a-url",
            boundary: .stage1
        )

        XCTAssertEqual(failure.category, .configuration)
        XCTAssertEqual(failure.reason, .invalidEndpoint)
        XCTAssertEqual(failure.recovery, .settings)
    }

    func testUnexpectedAnalysisFailureHasSafeConcreteLocalizedReasonAndNextStep() {
        let diagnostic = "provider-secret-body"
        let failure = AgentAnalysisFailure.model(diagnostic, boundary: .stage2)
        let reason = AgentAnalysisPipelinePresentation.failureReason(
            failure,
            locale: Locale(identifier: "en")
        )
        let nextStep = AgentAnalysisPipelinePresentation.failureNextStep(
            failure,
            locale: Locale(identifier: "en")
        )
        let label = AgentAnalysisPipelinePresentation.failureAccessibilityLabel(
            failure,
            locale: Locale(identifier: "en")
        )

        XCTAssertEqual(failure.category, .unrecoverable)
        XCTAssertEqual(failure.recovery, .none)
        XCTAssertTrue(reason.contains("unrecoverable"), reason)
        XCTAssertTrue(nextStep.contains("new analysis"), nextStep)
        XCTAssertFalse(reason.contains(diagnostic), reason)
        XCTAssertFalse(label.contains(diagnostic), label)
        XCTAssertFalse(reason.localizedCaseInsensitiveContains("network"), reason)
    }

    func testBridgeDispositionOwnsHTTPRecoveryMappingForBothAdapters() {
        let cases: [(Int, AgentBridgeFailureDisposition)] = [
            (401, .authentication),
            (404, .configuration),
            (408, .network(.timedOut)),
            (429, .network(.unavailable)),
            (503, .network(.unavailable)),
            (400, .unrecoverable),
        ]
        for (status, expected) in cases {
            let error = LLMError.http(status: status, body: "provider detail")
            let classification = AgentBridgeFailureClassifier.classify(error)
            XCTAssertEqual(
                AgentBridgeFailureClassifier.disposition(for: classification),
                expected,
                "HTTP \(status)"
            )
        }
    }

    func testBaseFailureAccessibilityIncludesReasonAndNextStep() {
        let failure = AgentAnalysisFailure(
            category: .network,
            reason: .networkUnavailable,
            recovery: .retry(.stage1),
            diagnostic: "offline"
        )
        let reason = AgentAnalysisPipelinePresentation.failureReason(failure)
        let nextStep = AgentAnalysisPipelinePresentation.failureNextStep(failure)
        let label = AgentAnalysisPipelinePresentation.failureAccessibilityLabel(failure)

        XCTAssertTrue(label.contains(reason))
        XCTAssertTrue(label.contains(nextStep))
        XCTAssertFalse(label == String(localized: "分析失败说明"))
    }

    func testAnalysisAndFollowUpShareTypedBridgeFailureClassification() throws {
        let error = LLMError.http(status: 503, body: "provider detail")
        guard case .http(let status, _) = AgentBridgeFailureClassifier.classify(error) else {
            return XCTFail("HTTP errors must be classified at the Bridge boundary")
        }
        XCTAssertEqual(status, 503)
        XCTAssertEqual(
            AgentAnalysisFailure.model("HTTP 503：provider detail", boundary: .stage1).recovery,
            .retry(.stage1)
        )
        XCTAssertEqual(
            try XCTUnwrap(AgentFollowUpFailure.classify(error)).recovery,
            .retry
        )
    }

    func testValidatorNormalizationObjectFailureIsContractRetry() {
        let failure = AgentAnalysisFailure.model(
            "归一化后不是 JSON 对象。",
            boundary: .stage2
        )

        XCTAssertEqual(failure.category, .contract)
        XCTAssertEqual(failure.reason, .contractExhausted)
        XCTAssertEqual(failure.recovery, .retry(.stage2))
        XCTAssertEqual(failure.cause, .modelContractOutput)
    }

    func testFollowUpHTTPPresentationMatchesSharedDisposition() throws {
        for status in [429, 500, 503] {
            let failure = try XCTUnwrap(
                AgentFollowUpFailure.classify(LLMError.http(status: status, body: "provider detail"))
            )
            XCTAssertEqual(failure.recovery, .retry, "HTTP \(status)")
            XCTAssertTrue(
                AgentFollowUpFailurePresentation.nextStep(failure, locale: Locale(identifier: "en"))
                    .localizedCaseInsensitiveContains("retry"),
                "HTTP \(status)"
            )
            XCTAssertFalse(
                AgentFollowUpFailurePresentation.reason(failure, locale: Locale(identifier: "en"))
                    .localizedCaseInsensitiveContains("unrecoverable"),
                "HTTP \(status)"
            )
        }

        let rejected = try XCTUnwrap(
            AgentFollowUpFailure.classify(LLMError.http(status: 400, body: "bad request"))
        )
        XCTAssertEqual(rejected.recovery, .none)
        XCTAssertTrue(
            AgentFollowUpFailurePresentation.reason(rejected, locale: Locale(identifier: "en"))
                .contains("400")
        )
        XCTAssertFalse(
            AgentFollowUpFailurePresentation.nextStep(rejected, locale: Locale(identifier: "en"))
                .localizedCaseInsensitiveContains("retry")
        )

        let unknown = try XCTUnwrap(
            AgentFollowUpFailure.classify(
                NSError(domain: "FinanceTests.Provider", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "provider-specific failure"
                ])
            )
        )
        XCTAssertEqual(unknown.cause, .providerFailure)
        XCTAssertEqual(unknown.recovery, .none)
        XCTAssertFalse(
            AgentFollowUpFailurePresentation.reason(unknown, locale: Locale(identifier: "en"))
                .localizedCaseInsensitiveContains("network")
        )
    }

    func testSettingsRecoveryRetiresFollowUpSessionAndUsesRepairedProvider() async throws {
        let snapshot = try eligibleSnapshot()
        let oldClient = ProviderCaptureClient(reply: "old reply")
        let repairedClient = ProviderCaptureClient(reply: "repaired reply")
        let factory = AgentFollowUpSessionFactory { providerKind, _ in
            providerKind == .deepseek ? oldClient : repairedClient
        }

        var oldSettings = coreSettings()
        oldSettings.provider.baseURL = "https://old.example/v1"
        oldSettings.provider.model = "old-model"
        var repairedSettings = oldSettings
        repairedSettings.provider.baseURL = "https://repaired.example/v1"
        repairedSettings.provider.model = "repaired-model"

        let record = AgentFollowUpRecord.make(
            security: shenzhen,
            settings: oldSettings,
            outcome: AnalysisOutcome(runID: AnalysisRunID(), snapshot: snapshot)
        )
        var session: AgentFollowUpSession? = factory.make(
            record: record,
            sourceSnapshot: snapshot,
            settings: oldSettings,
            sourceRunID: AnalysisRunID(),
            providerKind: .deepseek,
            security: shenzhen
        )
        _ = try await session?.send(
            userText: AgentFollowUpPresentation.text(.direction),
            cancel: CancelToken(),
            onReasoning: { _ in },
            onContent: { _ in }
        )

        var recovery = AgentSettingsRecoveryCoordinator()
        recovery.begin(.followUp)
        XCTAssertEqual(recovery.pendingIntent, .followUp)
        XCTAssertEqual(
            recovery.dismiss(
                settings: repairedSettings,
                providerKind: .openai,
                hasCredential: true
            ),
            .resumeFollowUp
        )

        // The view's resetFollowUpState() is represented by retiring this
        // reference. A new factory call must bind all provider identity fields
        // to the repaired settings rather than reusing the old actor/client.
        session = nil
        session = factory.make(
            record: AgentFollowUpRecord.make(
                security: shenzhen,
                settings: repairedSettings,
                outcome: AnalysisOutcome(runID: AnalysisRunID(), snapshot: snapshot)
            ),
            sourceSnapshot: snapshot,
            settings: repairedSettings,
            sourceRunID: AnalysisRunID(),
            providerKind: .openai,
            security: shenzhen
        )
        _ = try await session?.send(
            userText: AgentFollowUpPresentation.text(.direction),
            cancel: CancelToken(),
            onReasoning: { _ in },
            onContent: { _ in }
        )

        let oldProviders = await oldClient.providers()
        let repairedProviders = await repairedClient.providers()
        XCTAssertEqual(oldProviders.count, 1)
        XCTAssertEqual(repairedProviders.count, 1)
        XCTAssertEqual(oldProviders[0].baseURL, oldSettings.provider.baseURL)
        XCTAssertEqual(oldProviders[0].model, oldSettings.provider.model)
        XCTAssertEqual(repairedProviders[0].baseURL, repairedSettings.provider.baseURL)
        XCTAssertEqual(repairedProviders[0].model, repairedSettings.provider.model)
    }

    func testSettingsRecoveryPreservesFailedBubbleAndMakesRetryActionAvailable() throws {
        let failure = try XCTUnwrap(
            AgentFollowUpFailure.classify(LLMError.http(status: 401, body: "unauthorized"))
        )
        let turns = [
            AgentFollowUpTurn(
                id: "turn-1",
                userText: "What changed?",
                assistantText: "",
                isPeerComparison: false,
                failure: failure
            ),
            AgentFollowUpTurn(
                id: "turn-2",
                userText: "Compare peers",
                assistantText: "done",
                isPeerComparison: true
            ),
        ]

        let repaired = AgentFollowUpTranscriptRecovery.makeSettingsFailuresRetryable(turns)
        XCTAssertEqual(repaired.map(\.id), turns.map(\.id))
        XCTAssertEqual(repaired.map(\.userText), turns.map(\.userText))
        XCTAssertEqual(repaired.map(\.isPeerComparison), turns.map(\.isPeerComparison))
        XCTAssertEqual(repaired[0].failure?.recovery, .retry)
        XCTAssertEqual(repaired[0].failure?.cause, failure.cause)
        XCTAssertNil(repaired[1].failure)
    }

    func testHTTPServerFailuresRetryAndConfigured404RepairsSettings() {
        for status in [500, 502, 503, 504] {
            let message = try! XCTUnwrap(LLMError.http(status: status, body: "provider detail").errorDescription)
            let failure = AgentAnalysisFailure.model(message, boundary: .stage1)
            XCTAssertEqual(failure.category, .network)
            XCTAssertEqual(failure.reason, .networkUnavailable)
            XCTAssertEqual(failure.recovery, .retry(.stage1))
        }

        let message = try! XCTUnwrap(
            LLMError.http(status: 404, body: "configured endpoint route missing").errorDescription
        )
        let missingEndpoint = AgentAnalysisFailure.model(message, boundary: .stage2)
        XCTAssertEqual(missingEndpoint.category, .configuration)
        XCTAssertEqual(missingEndpoint.reason, .invalidEndpoint)
        XCTAssertEqual(missingEndpoint.recovery, .settings)
    }

    func testTraceProgramOverridesNeverReachTheRewriteList() throws {
        let url = traceDirectory.appendingPathComponent("trace.json")
        let trace = """
        {"program_overrides":[
          {"kind":"future_internal_rule","detail":"Stage1Normalizer/gate_trace/internal details"}
        ]}
        """
        try trace.write(to: url, atomically: true, encoding: .utf8)
        var outcome = AnalysisOutcome()
        outcome.recordURL = url

        // A trace override carries only an internal rule kind, so the card could
        // only ever show a contentless "program rule rewrite" row. It stays in
        // the audit trace file and is not projected into product copy at all.
        XCTAssertTrue(AgentOutcomeProjection.rewrites(stage2Raw: nil, outcome: outcome).isEmpty)
    }

    func testFieldLevelRewritesStillProjectWithBeforeAndAfter() throws {
        let raw = """
        {"decision":{"entry_price":11.20,"stop_loss_price":10.80,"order_type":"限价单"}}
        """
        var outcome = AnalysisOutcome()
        outcome.stage2 = try JSONValue.parse("""
        {"decision":{"entry_price":11.15,"stop_loss_price":10.80,"order_type":"限价单"}}
        """)

        let rewrites = AgentOutcomeProjection.rewrites(stage2Raw: raw, outcome: outcome)
        XCTAssertEqual(rewrites.map(\.field), [.entryPrice])
        let rewrite = try XCTUnwrap(rewrites.first)
        XCTAssertEqual(rewrite.before, "11.2")
        XCTAssertEqual(rewrite.after, "11.15")
        XCTAssertEqual(rewrite.reason, .entryBasisExtreme)
    }

    func testFollowUpFailuresExposeOnlyTypedAllowedRecoveryActions() throws {
        let network = try XCTUnwrap(AgentFollowUpFailure.classify(LLMError.transport("offline")))
        let timeout = try XCTUnwrap(AgentFollowUpFailure.classify(LLMError.http(status: 408, body: "timeout")))
        let contract = try XCTUnwrap(AgentFollowUpFailure.classify(
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "invalid payload"))
        ))
        let authentication = try XCTUnwrap(AgentFollowUpFailure.classify(
            LLMError.http(status: 401, body: "invalid key")
        ))
        let configuration = try XCTUnwrap(AgentFollowUpFailure.classify(LLMError.badURL("not-a-url")))
        let quota = try XCTUnwrap(AgentFollowUpFailure.classify(LLMError.quotaExhausted("quota")))
        let unrecoverable = try XCTUnwrap(AgentFollowUpFailure.classify(
            LLMError.trackingTokenBudgetInsufficient("budget")
        ))

        XCTAssertEqual(
            network,
            .init(
                category: .network,
                reason: .networkUnavailable,
                recovery: .retry,
                cause: .providerTransport
            )
        )
        XCTAssertEqual(
            timeout,
            .init(
                category: .network,
                reason: .requestTimedOut,
                recovery: .retry,
                cause: .modelHTTP(status: 408)
            )
        )
        XCTAssertEqual(
            contract,
            .init(
                category: .contract,
                reason: .contractExhausted,
                recovery: .retry,
                cause: .modelContractOutput
            )
        )
        XCTAssertEqual(authentication.recovery, .settings)
        XCTAssertEqual(authentication.category, .authentication)
        XCTAssertEqual(configuration.recovery, .settings)
        XCTAssertEqual(configuration.category, .configuration)
        XCTAssertEqual(quota.recovery, .settings)
        XCTAssertEqual(unrecoverable.recovery, .none)
        XCTAssertNil(AgentFollowUpFailure.classify(LLMError.cancelled))
        XCTAssertNil(AgentFollowUpFailure.classify(CancellationError()))
    }

    func testSafeFailureCausesKeepAnalysisAndFollowUpReasonsDistinct() throws {
        let decodingError = DecodingError.dataCorrupted(
            .init(codingPath: [], debugDescription: "provider-secret-body")
        )
        XCTAssertEqual(
            AgentBridgeFailureClassifier.classify(decodingError).cause,
            .modelContractOutput
        )

        let contract = AgentAnalysisFailure.model(
            "JSON 语法错误或被截断，修复后仍无法解析。",
            boundary: .stage1
        )
        let rejected = AgentAnalysisFailure.model(
            "HTTP 400：provider-secret-body",
            boundary: .stage1
        )
        let provider = AgentAnalysisFailure.model(
            "provider-secret-body",
            boundary: .stage1
        )
        let repository = AgentAnalysisFailure.thrownLoadError(
            NSError(
                domain: "FinanceTests.Repository",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "repository-secret-body"]
            )
        )

        XCTAssertEqual(contract.cause, .modelContractOutput)
        XCTAssertEqual(rejected.cause, .modelHTTP(status: 400))
        XCTAssertEqual(provider.cause, .providerFailure)
        XCTAssertEqual(repository.cause, .repositoryLoad)

        let locale = Locale(identifier: "en")
        let analysisReasons = [contract, rejected, provider, repository].map {
            AgentAnalysisPipelinePresentation.failureReason($0, locale: locale)
        }
        XCTAssertEqual(Set(analysisReasons).count, 4)
        XCTAssertFalse(analysisReasons.joined(separator: " ").contains("provider-secret-body"))
        XCTAssertFalse(
            AgentAnalysisPipelinePresentation.failureNextStep(repository, locale: locale)
                .contains("repository-secret-body")
        )

        let followUpFailures = [
            AgentFollowUpFailure(
                category: .contract,
                reason: .contractExhausted,
                recovery: .retry,
                cause: .modelContractOutput
            ),
            AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                cause: .modelHTTP(status: 400)
            ),
            AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                cause: .providerTransport
            ),
            AgentFollowUpFailure(
                category: .unrecoverable,
                reason: .unexpected,
                recovery: .none,
                cause: .repositoryLoad
            ),
        ]
        let followUpReasons = followUpFailures.map {
            AgentFollowUpFailurePresentation.reason($0, locale: locale)
        }
        XCTAssertEqual(Set(followUpReasons).count, 4)
        XCTAssertTrue(followUpReasons[1].contains("400"))
    }

    func testStageOneDiagnosisUsesClosedIdentitiesAndLocalizedHumanSemantics() throws {
        let outcome = AnalysisOutcome(stage1: .object([
            "cycle_position": .string("normal_channel"),
            "direction": .string("bearish"),
            "market_phase": .string("trending"),
        ]))
        let diagnosis = try XCTUnwrap(AgentNoPlanPresentation.diagnosis(from: outcome))
        XCTAssertEqual(diagnosis.cyclePosition, .normalChannel)
        XCTAssertEqual(diagnosis.direction, .bearish)
        XCTAssertEqual(diagnosis.marketPhase, .trending)
        XCTAssertEqual(AgentStage1DiagnosisPresentation.cycle(diagnosis.cyclePosition), String(localized: "正常通道"))
        XCTAssertEqual(AgentStage1DiagnosisPresentation.direction(diagnosis.direction), String(localized: "空头"))
        XCTAssertEqual(AgentStage1DiagnosisPresentation.phase(try XCTUnwrap(diagnosis.marketPhase)), String(localized: "趋势中"))
        XCTAssertFalse(AgentStage1DiagnosisPresentation.cycle(diagnosis.cyclePosition).contains("normal_channel"))
    }

    func testEnglishAnalysisChromeUsesCatalogTranslations() {
        let englishURL = try! XCTUnwrap(Bundle.main.url(forResource: "en", withExtension: "lproj"))
        let english = try! XCTUnwrap(Bundle(url: englishURL))
        func localized(_ key: String) -> String {
            english.localizedString(forKey: key, value: nil, table: "Localizable")
        }
        XCTAssertEqual(localized("分析管线"), "Analysis pipeline")
        XCTAssertEqual(localized("分析管线，5个步骤"), "Analysis pipeline, 5 steps")
        XCTAssertEqual(localized("前往设置"), "Open Settings")
        XCTAssertEqual(
            localized("前往设置以修复模型服务配置"),
            "Open Settings to fix the model service configuration"
        )
        XCTAssertEqual(localized("本地指标摘要"), "Local metrics summary")
        XCTAssertEqual(localized("区位"), "Zone")
        XCTAssertEqual(localized("用户消息：%@"), "User message: %@")
        XCTAssertEqual(localized("AI 回复：%@"), "AI response: %@")
        XCTAssertEqual(localized("追问输入"), "Follow-up input")
        XCTAssertEqual(
            localized("追问输入（暂不可用）"),
            "Follow-up input (temporarily unavailable)"
        )
        XCTAssertEqual(
            localized("数据质量诊断：%@。%@"),
            "Data quality diagnostics: %@. %@"
        )
        XCTAssertEqual(localized("区间上部"), "Upper range area")
        XCTAssertEqual(localized("区间上沿"), "Range high")
        XCTAssertEqual(
            localized("程序投票的方向依据是什么？"),
            "What supports the program's directional vote?"
        )
        XCTAssertEqual(
            localized("和同业比，这只股票算强还是弱？"),
            "Is this stock strong or weak compared with its peers?"
        )
        XCTAssertEqual(
            localized("模型输出在重试后仍不符合契约"),
            "The model output still violates the contract after retries"
        )
        XCTAssertEqual(localized("正常通道"), "Normal channel")
        XCTAssertEqual(localized("趋势中"), "Trending")
        XCTAssertEqual(localized("程序改写，共 %lld 项"), "%lld program rewrites")
        XCTAssertEqual(localized("参考计划说明"), "Reference plan information")
    }

    func testInjectedEnglishLocaleLocalizesPreformattedAgentAccessibilityChrome() {
        let english = Locale(identifier: "en")
        let failure = AgentAnalysisFailure(
            category: .contract,
            reason: .contractExhausted,
            recovery: .retry(.stage2),
            diagnostic: nil
        )

        XCTAssertEqual(
            AgentViewsSemanticLocalizer.zone("upper_third", locale: english),
            "Upper range area"
        )
        XCTAssertEqual(
            AgentBasisPresentation.semanticText(
                .init(domain: .breakoutEvent, machineCode: "failed"),
                locale: english
            ),
            "Failed breakout"
        )
        XCTAssertEqual(
            AgentFollowUpPresentation.text(.peers, locale: english),
            "Is this stock strong or weak compared with its peers?"
        )
        XCTAssertEqual(
            AgentAnalysisPipelinePresentation.failureAccessibilityLabel(failure, locale: english),
            "The model output still violates the contract after retries Retry this step. Completed analysis results will be kept."
        )
        XCTAssertFalse(
            AgentFollowUpFailurePresentation.reason(
                .init(category: .contract, reason: .contractExhausted, recovery: .retry),
                locale: english
            ).contains("追问")
        )
    }

    func testInjectedEnglishLocaleUsesMarketCodesInAgentChrome() {
        let english = Locale(identifier: "en")
        XCTAssertEqual(AgentViewsSemanticLocalizer.marketDisplayName(.sh, locale: english), "SH")
        XCTAssertEqual(AgentViewsSemanticLocalizer.marketDisplayName(.sz, locale: english), "SZ")
        XCTAssertEqual(AgentViewsSemanticLocalizer.marketDisplayName(.hk, locale: english), "HK")
        XCTAssertEqual(AgentViewsSemanticLocalizer.marketDisplayName(.us, locale: english), "US")
    }

    func testFinishedRunPublishesCompletedFiveStepProgress() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let collector = ProgressCollector()
        var loads = 0
        var constructed = 0
        let result = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed,
            onProgress: { collector.append($0) }
        )
        guard case .finished = result else {
            return XCTFail("expected finished run, got \(result)")
        }
        let last = try XCTUnwrap(collector.snapshots.last)
        XCTAssertEqual(last.status(for: .configuration).state, .completed)
        XCTAssertEqual(last.status(for: .dailyKline).state, .completed)
        XCTAssertEqual(last.status(for: .localFeatures).state, .completed)
        XCTAssertEqual(last.status(for: .stage1).state, .completed)
        XCTAssertEqual(last.status(for: .stage2).state, .completed)
        XCTAssertTrue(collector.snapshots.contains { $0.status(for: .configuration).state == .inProgress })
        XCTAssertTrue(collector.snapshots.contains { $0.status(for: .dailyKline).state == .inProgress })
        XCTAssertTrue(collector.snapshots.contains { $0.status(for: .localFeatures).state == .inProgress })
        XCTAssertTrue(collector.snapshots.contains { $0.status(for: .stage1).state == .inProgress })
        XCTAssertTrue(collector.snapshots.contains { $0.status(for: .stage2).state == .inProgress })
        XCTAssertEqual(constructed, 1)
        XCTAssertEqual(client.callCount, 2)
    }

    func testStageBoundaryRetryReusesValidatedSnapshotWithoutRepositoryRead() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        var repositoryReads = 0
        let retained = AgentAnalysisRetryArtifacts(
            boundary: .stage1,
            snapshot: snapshot,
            closedBarCount: snapshot.closedBars.count,
            diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
        )
        let result = await AgentAnalysisRunner.run(
            settings: coreSettings(),
            cancel: CancelToken(),
            callbacks: StreamCallbacks(),
            load: {
                repositoryReads += 1
                throw OutcomeError.unexpected
            },
            makeClient: { client },
            traceDirectory: traceDirectory,
            retainedArtifacts: retained
        )

        guard case .finished = result else {
            return XCTFail("retained snapshot retry should finish, got (result)")
        }
        XCTAssertEqual(repositoryReads, 0)
        XCTAssertEqual(client.callCount, 2)
    }

    func testStageTwoRetrySuppliesRetainedStageOneOnceBeforeForwarding() async throws {
        let retainedStageOne = JSONValue.object([
            "gate_result": .string("proceed"),
            "diagnosis": .string("retained-stage-one"),
        ])
        let wrapped = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: "wrapped-stage-two"),
        ])
        let client = AgentStage2RetryClient(wrapped: wrapped, stage1: retainedStageOne)
        let firstChunks = StreamChunkCollector()
        let secondChunks = StreamChunkCollector()

        let first = try await client.streamChat(
            messages: [ChatMessage(role: "user", content: "stage-one-request")],
            provider: coreSettings().provider,
            cancel: CancelToken(),
            onReasoning: { _ in },
            onContent: { firstChunks.append($0) }
        )

        XCTAssertEqual(try JSONValue.parse(first.content), retainedStageOne)
        XCTAssertEqual(firstChunks.values.joined(), first.content)
        XCTAssertEqual(wrapped.callCount, 0)

        let second = try await client.streamChat(
            messages: [ChatMessage(role: "user", content: "stage-two-request")],
            provider: coreSettings().provider,
            cancel: CancelToken(),
            onReasoning: { _ in },
            onContent: { secondChunks.append($0) }
        )

        XCTAssertEqual(second.content, "wrapped-stage-two")
        XCTAssertEqual(secondChunks.values.joined(), "wrapped-stage-two")
        XCTAssertEqual(wrapped.callCount, 1)
        XCTAssertEqual(wrapped.recordedUserTexts(at: 0), ["stage-two-request"])
    }

    func testRepositoryNetworkCancellationFinishesSilently() async {
        let result = await AgentAnalysisRunner.run(
            settings: coreSettings(),
            cancel: CancelToken(),
            callbacks: StreamCallbacks(),
            load: {
                throw DataSourceError.network(URLError(.cancelled))
            },
            makeClient: { AgentReplayStreamingClient(replies: []) },
            traceDirectory: traceDirectory
        )

        guard case .cancelled = result else {
            return XCTFail("repository cancellation must not surface as a failed pipeline: \(result)")
        }
    }

    func testStageOneWaitSkipsStageTwoAndStillConstructsClient() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: waitStage1JSON()),
        ])
        let collector = ProgressCollector()
        var loads = 0
        var constructed = 0
        let result = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed,
            onProgress: { collector.append($0) }
        )
        guard case .finished(_, let outcome) = result else {
            return XCTFail("expected finished wait path, got \(result)")
        }
        XCTAssertEqual(constructed, 1)
        XCTAssertEqual(client.callCount, 1)
        XCTAssertTrue(outcome.gateShortcircuited)
        let last = try XCTUnwrap(collector.snapshots.last)
        XCTAssertEqual(last.status(for: .stage1).state, .completed)
        XCTAssertEqual(last.status(for: .stage1).detail, .watchAndWait)
        XCTAssertEqual(last.status(for: .stage2).state, .skipped)
        XCTAssertEqual(last.status(for: .stage2).detail, .skipped)
    }

    func testMissingModelConfigurationFailsBeforeLoadOrClient() async throws {
        var settings = coreSettings()
        settings.provider.model = ""
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        var loads = 0
        var constructed = 0
        let result = await AgentAnalysisRunner.run(
            settings: settings,
            cancel: CancelToken(),
            callbacks: StreamCallbacks(),
            load: {
                loads += 1
                throw OutcomeError.unexpected
            },
            makeClient: {
                constructed += 1
                return client
            },
            traceDirectory: traceDirectory,
            readiness: AgentModelServiceReadiness(
                settings: settings,
                providerKind: .deepseek,
                hasCredential: true
            )
        )
        guard case .failed(let failure) = result else {
            return XCTFail("expected configuration failure, got \(result)")
        }
        XCTAssertEqual(failure.category, .configuration)
        XCTAssertEqual(failure.reason, .missingModel)
        XCTAssertEqual(failure.recovery, .settings)
        XCTAssertEqual(loads, 0)
        XCTAssertEqual(constructed, 0)
        XCTAssertEqual(client.callCount, 0)
    }

    func testConfigurationRecoveryStartsOnlyAfterSettingsBecomeEligible() {
        var settings = coreSettings()
        settings.provider.model = ""
        XCTAssertFalse(
            AgentConfigurationRecovery.shouldStartNewAttempt(
                settings: settings,
                providerKind: .deepseek,
                hasCredential: true
            )
        )

        settings.provider.model = "replay-model"
        XCTAssertFalse(
            AgentConfigurationRecovery.shouldStartNewAttempt(
                settings: settings,
                providerKind: .deepseek,
                hasCredential: false
            )
        )
        XCTAssertTrue(
            AgentConfigurationRecovery.shouldStartNewAttempt(
                settings: settings,
                providerKind: .deepseek,
                hasCredential: true
            )
        )
    }

    func testStaleGenerationCannotWriteBackToSession() async throws {
        let snapshot = try eligibleSnapshot()
        let session = AgentAnalysisRunSession()
        let entered = AsyncSignal()
        let gate = ReleaseGate()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])
        let firstGeneration = await session.beginVisit()
        let task = Task {
            await AgentAnalysisRunner.run(
                settings: coreSettings(),
                cancel: CancelToken(),
                callbacks: StreamCallbacks(),
                load: {
                    await entered.ping()
                    await gate.wait()
                    return .eligible(
                        snapshot: snapshot,
                        closedBarCount: snapshot.closedBars.count,
                        diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                    )
                },
                makeClient: { client },
                traceDirectory: traceDirectory,
                session: session,
                generation: firstGeneration
            )
        }
        await entered.wait()
        _ = await session.beginVisit()
        let midResult = await session.result
        let midProgress = await session.progress
        XCTAssertNil(midResult)
        XCTAssertEqual(midProgress.status(for: .configuration).state, .waiting)
        await gate.open()
        let returned = await task.value
        guard case .finished = returned else {
            return XCTFail("stale run still computes, got \(returned)")
        }
        let finalResult = await session.result
        let finalProgress = await session.progress
        XCTAssertNil(finalResult)
        XCTAssertEqual(finalProgress.status(for: .configuration).state, .waiting)
        XCTAssertEqual(client.callCount, 2)
    }

    @MainActor
    func testPageDisappearanceCancelsBaseAnalysisBeforeStageTwoAndRejectsLateStream() async throws {
        let snapshot = try eligibleSnapshot()
        let entered = AsyncSignal()
        let lateReady = AsyncSignal()
        let releaseLate = ReleaseGate()
        let client = CancellationProbeClient(
            entered: entered,
            lateReady: lateReady,
            releaseLate: releaseLate
        )
        let lifecycle = AgentAnalysisPageTaskLifecycle()
        let chunks = StreamChunkCollector()
        let results = AnalysisResultCollector()
        let settings = coreSettings()
        let traceDirectory = self.traceDirectory!
        let task = lifecycle.start { token in
            let result = await AgentAnalysisRunner.run(
                settings: settings,
                cancel: token,
                callbacks: StreamCallbacks(
                    onContentToken: { _, _ in
                        guard lifecycle.accepts(token) else { return }
                        chunks.append("accepted")
                    }
                ),
                load: {
                    .eligible(
                        snapshot: snapshot,
                        closedBarCount: snapshot.closedBars.count,
                        diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                    )
                },
                makeClient: { client },
                traceDirectory: traceDirectory
            )
            await results.store(result)
        }

        await entered.wait()
        lifecycle.onDisappear()
        await lateReady.wait()

        let replacementStarted = AsyncSignal()
        let replacement = lifecycle.start { _ in
            await replacementStarted.ping()
            try? await Task.sleep(nanoseconds: 10_000_000_000)
        }
        await replacementStarted.wait()
        await releaseLate.open()
        _ = await task.value
        lifecycle.onDisappear()
        _ = await replacement.value

        XCTAssertTrue(task.isCancelled)
        XCTAssertTrue(replacement.isCancelled)
        let baseSawCancellation = await client.sawCancellation()
        let baseSawTokenCancellation = await client.sawTokenCancellation()
        let baseCallCount = await client.callCount()
        let baseLateCallbackDelivered = await client.lateCallbackDelivered()
        XCTAssertTrue(baseSawCancellation)
        XCTAssertTrue(baseSawTokenCancellation)
        XCTAssertEqual(baseCallCount, 1)
        XCTAssertTrue(baseLateCallbackDelivered)
        XCTAssertTrue(chunks.values.isEmpty)
        let result = await results.value
        guard case .cancelled = result else {
            return XCTFail("cancelled base analysis must finish silently, got \(String(describing: result))")
        }
    }

    @MainActor
    func testPageDisappearanceCancelsFollowUpAndRejectsLateStreamInNewVisit() async throws {
        let snapshot = try eligibleSnapshot()
        let entered = AsyncSignal()
        let lateReady = AsyncSignal()
        let releaseLate = ReleaseGate()
        let client = CancellationProbeClient(
            entered: entered,
            lateReady: lateReady,
            releaseLate: releaseLate
        )
        let session = AgentFollowUpSession(
            record: AgentFollowUpRecord.make(
                security: shenzhen,
                settings: coreSettings(),
                outcome: AnalysisOutcome(runID: AnalysisRunID(), snapshot: snapshot)
            ),
            sourceSnapshot: snapshot,
            settings: coreSettings(),
            sourceRunID: AnalysisRunID(),
            client: client
        )
        let lifecycle = AgentAnalysisPageTaskLifecycle()
        let chunks = StreamChunkCollector()
        let task = lifecycle.start { token in
            do {
                _ = try await session.send(
                    userText: AgentFollowUpPresentation.text(.direction),
                    cancel: token,
                    onReasoning: { _ in },
                    onContent: { chunk in
                        guard lifecycle.accepts(token) else { return }
                        chunks.append(chunk)
                    }
                )
            } catch {
                // The page lifecycle owns cancellation; no follow-up result is accepted.
            }
        }

        await entered.wait()
        lifecycle.onDisappear()
        await lateReady.wait()

        let replacementStarted = AsyncSignal()
        let replacement = lifecycle.start { _ in
            await replacementStarted.ping()
            try? await Task.sleep(nanoseconds: 10_000_000_000)
        }
        await replacementStarted.wait()
        await releaseLate.open()
        _ = await task.value
        lifecycle.onDisappear()
        _ = await replacement.value

        XCTAssertTrue(task.isCancelled)
        XCTAssertTrue(replacement.isCancelled)
        let followUpSawCancellation = await client.sawCancellation()
        let followUpSawTokenCancellation = await client.sawTokenCancellation()
        let followUpCallCount = await client.callCount()
        let followUpLateCallbackDelivered = await client.lateCallbackDelivered()
        XCTAssertTrue(followUpSawCancellation)
        XCTAssertTrue(followUpSawTokenCancellation)
        XCTAssertEqual(followUpCallCount, 1)
        XCTAssertTrue(followUpLateCallbackDelivered)
        XCTAssertTrue(chunks.values.isEmpty)
        let events = await session.followUpEvents
        XCTAssertEqual(events.last?.cancelled, true)
    }

    func testIndependentRunsRecomputeWhenModelOrStanceOrEntryChanges() async throws {
        let snapshot = try eligibleSnapshot()
        var loads = 0
        var constructed = 0
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
            AgentScriptedLLMReply(content: validStage1JSON()),
            AgentScriptedLLMReply(content: validStage2NoOrderJSON()),
        ])

        _ = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 1)

        var otherModel = coreSettings()
        otherModel.provider.model = "other-model"
        _ = await runAnalysis(
            client: client,
            snapshot: snapshot,
            settings: otherModel,
            loads: &loads,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 2)

        var otherStance = coreSettings()
        otherStance.general.decisionStance = .aggressive
        _ = await runAnalysis(
            client: client,
            snapshot: snapshot,
            settings: otherStance,
            loads: &loads,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 3)

        _ = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 4)

        _ = await runAnalysis(
            client: client,
            snapshot: snapshot,
            loads: &loads,
            constructed: &constructed
        )
        XCTAssertEqual(constructed, 5)
        XCTAssertEqual(loads, 5)
        XCTAssertEqual(client.callCount, 10)
    }

    func testUserCacheClearRemovesTraceDirectory() async throws {
        let marker = AgentCorePaths.recordsPendingDir
            .appendingPathComponent("ticket10-trace-\(UUID().uuidString).json")
        try FileManager.default.createDirectory(
            at: AgentCorePaths.recordsPendingDir,
            withIntermediateDirectories: true
        )
        try Data("trace".utf8).write(to: marker)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))

        await AgentCacheMaintenance.clearUserCaches()
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testFollowUpUsesFrozenSnapshotAndDoesNotWriteFollowupsFile() async throws {
        let snapshot = try eligibleSnapshot()
        let identity = AnalysisSnapshotIdentity(snapshot: snapshot)
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: "方向由五信号投票裁定。", chunks: ["方向", "由五信号投票裁定。"]),
        ])
        let session = AgentFollowUpSession(
            record: AgentFollowUpRecord.make(
                security: shenzhen,
                settings: coreSettings(),
                outcome: AnalysisOutcome(runID: AnalysisRunID(), snapshot: snapshot)
            ),
            sourceSnapshot: snapshot,
            settings: coreSettings(),
            sourceRunID: AnalysisRunID(),
            client: client
        )

        let pending = AgentCorePaths.recordsPendingDir
        let before = followupFiles(in: pending)
        let streamed = StreamChunkCollector()
        let reply = try await session.send(
            userText: AgentFollowUpPresentation.text(.direction),
            cancel: CancelToken(),
            onReasoning: { _ in },
            onContent: { streamed.append($0) }
        )
        XCTAssertEqual(reply.reply, "方向由五信号投票裁定。")
        XCTAssertEqual(streamed.values.joined(), "方向由五信号投票裁定。")
        XCTAssertEqual(client.callCount, 1)
        let payload = client.recordedUserTexts(at: 0).joined(separator: "\n")
        XCTAssertTrue(payload.contains(identity.barsFingerprint), payload)
        XCTAssertTrue(payload.contains("禁止刷新行情"), payload)
        let frozen = await session.frozenSnapshotIdentity
        XCTAssertEqual(frozen?.barsFingerprint, identity.barsFingerprint)
        XCTAssertEqual(followupFiles(in: pending), before)
        XCTAssertEqual(coreSettings().provider.apiKey, "")
    }

    func testPeerFollowUpDeclaresMissingCrossSection() async throws {
        let snapshot = try eligibleSnapshot()
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: "本次分析未纳入板块横截面数据。"),
        ])
        let session = AgentFollowUpSession(
            record: AgentFollowUpRecord.make(
                security: shenzhen,
                settings: coreSettings(),
                outcome: AnalysisOutcome(runID: AnalysisRunID(), snapshot: snapshot)
            ),
            sourceSnapshot: snapshot,
            settings: coreSettings(),
            sourceRunID: AnalysisRunID(),
            client: client
        )
        _ = try await session.send(
            userText: AgentFollowUpPresentation.text(.peers),
            cancel: CancelToken(),
            onReasoning: { _ in },
            onContent: { _ in }
        )
        let payload = client.recordedUserTexts(at: 0).joined(separator: "\n")
        XCTAssertTrue(payload.contains("未纳入板块横截面数据"), payload)
        XCTAssertTrue(AgentFollowUpSemantics.isPeerComparison(AgentFollowUpPresentation.text(.peers)))
        XCTAssertTrue(AgentFollowUpSemantics.isPeerComparison("How does it compare with its peers?"))
        XCTAssertEqual(AgentFollowUpSuggestion.allCases.count, 4)
        XCTAssertEqual(Set(AgentFollowUpSuggestion.allCases.map(AgentFollowUpPresentation.text)).count, 4)
        XCTAssertTrue(AgentFollowUpSuggestion.allCases.contains(where: \.isPeerComparison))
        let system = client.recordedMessages[0].first { $0.role == "system" }?.content ?? ""
        XCTAssertTrue(system.contains("板块横截面"), system)
        XCTAssertEqual(
            AgentFollowUpPresentation.crossSectionNotice,
            String(localized: "本次分析未纳入板块横截面数据。")
        )
    }

    func testPrefixChainStage2OmitsKlineTables() throws {
        let snapshot = try eligibleSnapshot()
        let frame = snapshot.asKlineFrame()
        let assembler = PromptAssembler()
        var settings = coreSettings()
        settings.provider.baseURL = ProviderKind.deepseek.defaultBaseURL
        settings.provider.model = ProviderKind.deepseek.defaultModel
        XCTAssertTrue(supportsKvPrefixChain(settings.provider))

        let stage1 = assembler.buildStage1(frame: frame, settings: settings)
        let stage2 = assembler.buildStage2(
            stage1Messages: stage1,
            stage1JSON: .object(["gate_result": .string("proceed")]),
            frame: frame,
            strategyFiles: [],
            settings: settings
        )
        let user = try XCTUnwrap(stage2.last?.content)
        XCTAssertTrue(user.contains("已包含在上方阶段一"), user)
        XCTAssertFalse(user.contains("## K线数据(共"), user)
        XCTAssertFalse(user.contains("## K线几何特征(程序预计算，仅作逐棒客观辅助"), user)

        settings.provider.baseURL = ProviderKind.openai.defaultBaseURL
        settings.provider.model = ProviderKind.openai.defaultModel
        XCTAssertFalse(supportsKvPrefixChain(settings.provider))
        let standalone = assembler.buildStage2(
            stage1Messages: stage1,
            stage1JSON: .object(["gate_result": .string("proceed")]),
            frame: frame,
            strategyFiles: [],
            settings: settings
        )
        let standaloneUser = try XCTUnwrap(standalone.last?.content)
        XCTAssertTrue(standaloneUser.contains("## K线数据(共"), standaloneUser)
        XCTAssertTrue(standaloneUser.contains("## K线几何特征(程序预计算，仅作逐棒客观辅助"), standaloneUser)
    }

    func testIneligibleResultIsNotCached() async throws {
        let client = AgentReplayStreamingClient(replies: [
            AgentScriptedLLMReply(content: validStage1JSON()),
        ])
        var loads = 0
        var constructed = 0
        let first = await AgentAnalysisRunner.run(
            settings: coreSettings(),
            cancel: CancelToken(),
            callbacks: StreamCallbacks(),
            load: {
                loads += 1
                return try emptyLoad()
            },
            makeClient: {
                constructed += 1
                return client
            },
            traceDirectory: traceDirectory
        )
        _ = await AgentAnalysisRunner.run(
            settings: coreSettings(),
            cancel: CancelToken(),
            callbacks: StreamCallbacks(),
            load: {
                loads += 1
                return try emptyLoad()
            },
            makeClient: {
                constructed += 1
                return client
            },
            traceDirectory: traceDirectory
        )
        XCTAssertEqual(loads, 2)
        XCTAssertEqual(constructed, 0)
        XCTAssertEqual(client.callCount, 0)
        guard case .failed = first else {
            return XCTFail("expected technical failure, got \(first)")
        }
    }

    func testCoreSettingsKeepAPIKeyEmptyForFollowUp() {
        let settings = coreSettings()
        XCTAssertEqual(settings.provider.apiKey, "")
        XCTAssertEqual(settings.general.decisionStance, .conservative)
    }

    private func runAnalysis(
        client: AgentReplayStreamingClient,
        snapshot: AnalysisSnapshot,
        settings: AgentCoreSettings? = nil,
        loads: inout Int,
        constructed: inout Int,
        onProgress: (@Sendable (AgentAnalysisPipelineProgress) -> Void)? = nil
    ) async -> AgentAnalysisResult {
        let counters = CallCounters()
        let result = await AgentAnalysisRunner.run(
            settings: settings ?? coreSettings(),
            cancel: CancelToken(),
            callbacks: StreamCallbacks(),
            load: {
                counters.loads += 1
                return .eligible(
                    snapshot: snapshot,
                    closedBarCount: snapshot.closedBars.count,
                    diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
                )
            },
            makeClient: {
                counters.constructed += 1
                return client
            },
            traceDirectory: traceDirectory,
            onProgress: onProgress
        )
        loads += counters.loads
        constructed += counters.constructed
        return result
    }

    private final class CallCounters: @unchecked Sendable {
        var loads = 0
        var constructed = 0
    }

    private final class ProgressCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [AgentAnalysisPipelineProgress] = []

        var snapshots: [AgentAnalysisPipelineProgress] {
            lock.lock(); defer { lock.unlock() }
            return values
        }

        func append(_ value: AgentAnalysisPipelineProgress) {
            lock.lock(); values.append(value); lock.unlock()
        }
    }

    private final class StreamChunkCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var collected: [String] = []

        var values: [String] {
            lock.lock(); defer { lock.unlock() }
            return collected
        }

        func append(_ chunk: String) {
            lock.lock(); collected.append(chunk); lock.unlock()
        }
    }

    private actor AnalysisResultCollector {
        private(set) var value: AgentAnalysisResult?

        func store(_ result: AgentAnalysisResult) {
            value = result
        }
    }

    private final class ProviderCaptureClient: LLMStreamingClient, @unchecked Sendable {
        private let state = ProviderCaptureState()
        private let reply: String

        init(reply: String) {
            self.reply = reply
        }

        func providers() async -> [ProviderSettings] {
            await state.providers
        }

        func streamChat(
            messages: [ChatMessage],
            provider: ProviderSettings,
            cancel: CancelToken,
            onReasoning: @escaping @Sendable (String) -> Void,
            onContent: @escaping @Sendable (String) -> Void
        ) async throws -> AIReply {
            guard !cancel.isCancelled else { throw LLMError.cancelled }
            await state.record(provider)
            onContent(reply)
            return AIReply(content: reply, reasoningContent: "", usage: AIUsage())
        }
    }

    private actor ProviderCaptureState {
        private(set) var providers: [ProviderSettings] = []

        func record(_ provider: ProviderSettings) {
            providers.append(provider)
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

    private final class CancellationProbeClient: LLMStreamingClient, @unchecked Sendable {
        private let state = CancellationProbeState()
        private let entered: AsyncSignal
        private let lateReady: AsyncSignal?
        private let releaseLate: ReleaseGate?

        init(
            entered: AsyncSignal,
            lateReady: AsyncSignal? = nil,
            releaseLate: ReleaseGate? = nil
        ) {
            self.entered = entered
            self.lateReady = lateReady
            self.releaseLate = releaseLate
        }

        func callCount() async -> Int {
            await state.callCount
        }

        func sawCancellation() async -> Bool {
            await state.sawCancellation
        }

        func sawTokenCancellation() async -> Bool {
            await state.sawTokenCancellation
        }

        func lateCallbackDelivered() async -> Bool {
            await state.lateCallbackDelivered
        }

        func streamChat(
            messages: [ChatMessage],
            provider: ProviderSettings,
            cancel: CancelToken,
            onReasoning: @escaping @Sendable (String) -> Void,
            onContent: @escaping @Sendable (String) -> Void
        ) async throws -> AIReply {
            await state.recordCall()
            await entered.ping()

            do {
                try await Task.sleep(nanoseconds: 10_000_000_000)
            } catch is CancellationError {
                guard cancel.isCancelled || Task.isCancelled else {
                    throw LLMError.cancelled
                }
                await state.recordCancellation(tokenWasCancelled: cancel.isCancelled)
                if let lateReady { await lateReady.ping() }
                if let releaseLate { await releaseLate.wait() }
                await state.recordLateCallback()
                onContent("late chunk")
                throw LLMError.cancelled
            }
            guard cancel.isCancelled || Task.isCancelled else {
                return AIReply(content: "unexpected", reasoningContent: "", usage: AIUsage())
            }
            await state.recordCancellation(tokenWasCancelled: cancel.isCancelled)
            throw LLMError.cancelled
        }
    }

    private actor CancellationProbeState {
        private(set) var callCount = 0
        private(set) var sawCancellation = false
        private(set) var sawTokenCancellation = false
        private(set) var lateCallbackDelivered = false

        func recordCall() {
            callCount += 1
        }

        func recordCancellation(tokenWasCancelled: Bool) {
            sawCancellation = true
            sawTokenCancellation = sawTokenCancellation || tokenWasCancelled
        }

        func recordLateCallback() {
            lateCallbackDelivered = true
        }
    }

    private func followupFiles(in directory: URL) -> Set<String> {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(items.filter { $0.hasSuffix(".followups.jsonl") })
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
            repositoryName: "followup-repository",
            repositoryCacheIdentity: "followup-repository"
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

    private func emptyLoad() throws -> AgentSnapshotLoadResult {
        let security = SecurityID(market: .sz, code: "000002")
        let facts = try RepositoryKlineQualityPipeline.makeFetchFacts(
            security: security,
            dataSourceKind: .automatic,
            repositoryName: "followup-repository",
            repositoryCacheIdentity: "followup-repository"
        ).get()
        let outcome = RepositoryKlineQualityPipeline.evaluate(
            bars: [],
            security: security,
            fetch: facts,
            now: Date(),
            calendar: calendar
        )
        guard case .failed(let failure) = outcome else {
            XCTFail("expected empty quality failure, got \(outcome)")
            throw OutcomeError.unexpected
        }
        return .failed(.repository(failure))
    }

    private func waitStage1JSON() -> String {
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
            "gate_result": "wait",
        ])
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
