import SwiftUI

enum AgentDataQualityPresentation {
    static func issue(_ code: DataQualityIssueCode, locale: Locale = .current) -> String {
        switch code {
        case .emptyBars: return AgentViewsSemanticLocalizer.localized("未取得 K 线", locale: locale)
        case .insufficientClosedBars: return AgentViewsSemanticLocalizer.localized("已收盘 K 线少于目标数量", locale: locale)
        case .outOfOrderTimestamps: return AgentViewsSemanticLocalizer.localized("K 线时间顺序异常", locale: locale)
        case .duplicateTimestamps: return AgentViewsSemanticLocalizer.localized("K 线包含重复时间", locale: locale)
        case .nonFiniteOHLC: return AgentViewsSemanticLocalizer.localized("K 线包含无效价格", locale: locale)
        case .invalidOHLCConsistency: return AgentViewsSemanticLocalizer.localized("K 线高低价关系异常", locale: locale)
        case .staleData: return AgentViewsSemanticLocalizer.localized("最新 K 线可能陈旧", locale: locale)
        case .unknownCalendarCannotAssertFreshness: return AgentViewsSemanticLocalizer.localized("交易日历不足以确认新鲜度", locale: locale)
        case .continuityGap: return AgentViewsSemanticLocalizer.localized("K 线序列存在连续性缺口", locale: locale)
        case .formingBarInSnapshot: return AgentViewsSemanticLocalizer.localized("已排除尚未收盘的 K 线", locale: locale)
        }
    }

    static func continuation(closedBarCount: Int, locale: Locale = .current) -> String {
        String(
            format: AgentViewsSemanticLocalizer.localized("已基于 %lld 根现有已收盘日 K 继续分析", locale: locale), locale: locale,
            Int64(closedBarCount)
        )
    }

    static func accessibilityLabel(_ diagnostics: AgentKlineQualityDiagnostics, locale: Locale = .current) -> String {
        let details = diagnostics.issueCodes.map { issue($0, locale: locale) }
            .joined(separator: AgentViewsSemanticLocalizer.localized("；", locale: locale))
        return String(
            format: AgentViewsSemanticLocalizer.localized("数据质量诊断：%@。%@", locale: locale), locale: locale,
            details, continuation(closedBarCount: diagnostics.closedBarCount, locale: locale)
        )
    }
}

enum AgentStage1DiagnosisPresentation {
    static func cycle(_ identity: AgentStage1CyclePosition, locale: Locale = .current) -> String {
        switch identity {
        case .spike: return AgentViewsSemanticLocalizer.localized("尖峰", locale: locale)
        case .microChannel: return AgentViewsSemanticLocalizer.localized("微型通道", locale: locale)
        case .tightChannel: return AgentViewsSemanticLocalizer.localized("窄通道", locale: locale)
        case .normalChannel: return AgentViewsSemanticLocalizer.localized("正常通道", locale: locale)
        case .broadChannel: return AgentViewsSemanticLocalizer.localized("宽通道", locale: locale)
        case .trendingTradingRange: return AgentViewsSemanticLocalizer.localized("趋势型震荡", locale: locale)
        case .tradingRange: return AgentViewsSemanticLocalizer.localized("震荡区间", locale: locale)
        case .extremeTradingRange: return AgentViewsSemanticLocalizer.localized("极端震荡", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func direction(_ identity: AgentStage1Direction, locale: Locale = .current) -> String {
        switch identity {
        case .bullish: return AgentViewsSemanticLocalizer.localized("多头", locale: locale)
        case .bearish: return AgentViewsSemanticLocalizer.localized("空头", locale: locale)
        case .neutral: return AgentViewsSemanticLocalizer.localized("中性", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    static func phase(_ identity: AgentStage1MarketPhase, locale: Locale = .current) -> String {
        switch identity {
        case .stable: return AgentViewsSemanticLocalizer.localized("稳定", locale: locale)
        case .transitioning: return AgentViewsSemanticLocalizer.localized("转换中", locale: locale)
        case .trending: return AgentViewsSemanticLocalizer.localized("趋势中", locale: locale)
        case .unknown: return AgentViewsSemanticLocalizer.localized("未知", locale: locale)
        }
    }

    /// Bullish and bearish route through the user's configured gain/loss
    /// convention, so a bullish diagnosis carries the same colour as a rising
    /// quote. Neutral and unknown stay on the flat token and never fake a side.
    static func directionValue(_ identity: AgentStage1Direction) -> Double? {
        switch identity {
        case .bullish: return 1
        case .bearish: return -1
        case .neutral, .unknown: return nil
        }
    }

    static func directionColor(_ identity: AgentStage1Direction) -> Color {
        UpDownColor.for_(directionValue(identity))
    }

    static func accessibilityLabel(_ model: AgentStage1DiagnosisModel, locale: Locale = .current) -> String {
        var parts = [
            AgentViewsSemanticLocalizer.localized("阶段一诊断结果", locale: locale),
            AgentViewsSemanticLocalizer.localized("周期", locale: locale) + " " + cycle(model.cyclePosition, locale: locale),
            AgentViewsSemanticLocalizer.localized("方向", locale: locale) + " " + direction(model.direction, locale: locale),
        ]
        if let phase = model.marketPhase {
            parts.append(AgentViewsSemanticLocalizer.localized("阶段", locale: locale) + " " + self.phase(phase, locale: locale))
        }
        return parts.joined(separator: AgentViewsSemanticLocalizer.localized("，", locale: locale))
    }
}

/// Owns cancellable work for a single visit to the analysis page.
/// Keeping this at the View boundary makes leaving the destination the one
/// lifecycle edge that cancels both the task and its streaming token.
final class AgentAnalysisPageTaskLifecycle: @unchecked Sendable {
    typealias Operation = @MainActor @Sendable (CancelToken) async -> Void

    private let lock = NSLock()
    private var activeToken: CancelToken?
    private var activeTask: Task<Void, Never>?

    @discardableResult
    func start(operation: @escaping Operation) -> Task<Void, Never> {
        cancelActive()

        let token = CancelToken()
        lock.lock()
        activeToken = token
        lock.unlock()

        let task = Task { @MainActor in
            await operation(token)
        }

        lock.lock()
        let shouldKeepTask = activeToken === token
        if shouldKeepTask {
            activeTask = task
        }
        lock.unlock()

        if !shouldKeepTask {
            task.cancel()
        }
        return task
    }

    func cancel() {
        cancelActive()
    }

    func onDisappear() {
        cancelActive()
    }

    func accepts(_ token: CancelToken) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeToken === token && !token.isCancelled
    }

    private func cancelActive() {
        lock.lock()
        let token = activeToken
        let task = activeTask
        activeToken = nil
        activeTask = nil
        lock.unlock()

        token?.cancel()
        task?.cancel()
    }
}

struct AgentAnalysisFlowView: View {
    let security: SecurityID
    let name: String

    @Environment(\.locale) private var locale
    @EnvironmentObject private var agentSettings: AgentSettingsStore
    @State private var confirmed: Bool

    init(security: SecurityID, name: String) {
        self.security = security
        self.name = name
        _confirmed = State(initialValue: AgentOutboundConfirmationStore.hasConfirmed())
    }

    var body: some View {
        Group {
            if confirmed {
                AgentConversationView(security: security, name: name)
            } else {
                AgentOutboundConfirmationView(security: security, name: name) {
                    AgentOutboundConfirmationStore.markConfirmed()
                    confirmed = true
                }
            }
        }
        .hidesAppTabBar()
        .appDetailChrome(
            title: headerTitle,
            subtitle: headerSubtitle,
            identifier: confirmed ? "agent-conversation" : "agent-confirm"
        )
        // The application shell keeps dense market tables at its product size. The
        // analysis destination is long-form content and must remain usable with the
        // user's larger Dynamic Type setting.
        .dynamicTypeSize(.xSmall ... .accessibility5)
    }

    private var headerTitle: Text {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Text(verbatim: trimmed.isEmpty ? security.code : trimmed)
    }

    private var headerSubtitle: Text {
        Text(verbatim: "\(AgentViewsSemanticLocalizer.marketDisplayName(security.market, locale: locale)) · \(security.code) · \(agentSettings.model)")
    }
}

struct AgentConversationView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore

    let security: SecurityID
    let name: String

    @State private var analysisLifecycle = AgentAnalysisPageTaskLifecycle()
    @State private var analysisTask: Task<Void, Never>?
    @State private var runGeneration = 0
    @State private var pipelineProgress = AgentAnalysisPipelineProgress.fresh()
    @State private var deterministicSummary: AgentDeterministicSummary?
    @State private var showsConclusion = false
    @State private var noPlan: AgentNoPlanSemanticModel?
    @State private var analysisResult: AgentAnalysisResultModel?
    @State private var isAnalysisStreaming = false
    @State private var diagnosis: AgentStage1DiagnosisModel?
    @State private var rewrites: [AgentProgramRewrite] = []
    @State private var stage2RawResponse: String?
    @State private var retainedSnapshot: AnalysisSnapshot?
    @State private var retainedOutcome: AnalysisOutcome?
    @State private var basisModel: AgentBasisDisclosureModel?
    @State private var basisExpanded = false
    @State private var askedSuggestionIDs: Set<String> = []
    @State private var followUpDraft = ""
    @State private var followUpTurns: [AgentFollowUpTurn] = []
    @State private var followUpStreaming = ""
    @State private var followUpGeneration = 0
    @State private var followUpLifecycle = AgentAnalysisPageTaskLifecycle()
    @State private var followUpTask: Task<Void, Never>?
    @State private var followUpSession: AgentFollowUpSession?
    @State private var showsPeerNotice = false
    @State private var isFollowUpStreaming = false
    @State private var analysisSession = AgentAnalysisRunSession()
    @State private var retryArtifacts: AgentAnalysisRetryArtifacts?
    @State private var showsAgentSettings = false
    @State private var settingsRecovery = AgentSettingsRecoveryCoordinator()

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AgentAnalysisPipelineCard(
                        progress: pipelineProgress,
                        modelName: agentSettings.model,
                        onRetry: { retryAnalysis(at: $0) },
                        onSettings: {
                            settingsRecovery.begin(.baseAnalysis)
                            showsAgentSettings = true
                        }
                    )
                    if let deterministicSummary {
                        AgentDeterministicSummaryView(summary: deterministicSummary, market: security.market)
                    }
                    if !pipelineProgress.diagnostics.issues.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: AgentDataQualityPresentation.continuation(
                                closedBarCount: pipelineProgress.diagnostics.closedBarCount, locale: locale
                            ))
                            ForEach(pipelineProgress.diagnostics.issueCodes, id: \.rawValue) { code in
                                Text(verbatim: AgentDataQualityPresentation.issue(code, locale: locale))
                            }
                        }
                            .font(DesignTypography.text(.caption, weight: .medium))
                            .foregroundStyle(DesignTokens.amber)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: AgentDataQualityPresentation.accessibilityLabel(
                                pipelineProgress.diagnostics, locale: locale
                            )))
                            .accessibilityIdentifier("agent.summary.quality-diagnostic")
                    }
                    if let basisModel {
                        AgentBasisDisclosureView(
                            model: basisModel,
                            contentWidth: max(proxy.size.width - 32, 0),
                            isExpanded: $basisExpanded
                        )
                    }
                    // Stage 2 streams a JSON contract, not prose. Showing the raw
                    // tokens put an unreadable payload in the transcript, so the
                    // live signal stays a progress line and the sealed result is
                    // rendered as a structured card below.
                    if isAnalysisStreaming {
                        Text("正在生成分析结论")
                            .font(DesignTypography.text(.callout, weight: .regular))
                            .foregroundStyle(DesignTokens.fg2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("agent.conversation.stream")
                    }
                    if let diagnosis {
                        diagnosisBlock(diagnosis)
                    }
                    if let analysisResult {
                        AgentAnalysisResultCard(model: analysisResult, market: security.market)
                    }
                    if let noPlan {
                        AgentNoPlanCard(model: noPlan)
                    }
                    if !rewrites.isEmpty {
                        rewriteBlock
                    }
                    if let activeFailure {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: AgentAnalysisPipelinePresentation.failureReason(activeFailure, locale: locale))
                                .font(DesignTypography.text(.body, weight: .semibold))
                                .foregroundStyle(DesignTokens.amber)
                            Text(verbatim: AgentAnalysisPipelinePresentation.failureNextStep(activeFailure, locale: locale))
                                .font(DesignTypography.text(.callout, weight: .regular))
                                .foregroundStyle(DesignTokens.fg2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(Text(verbatim: AgentAnalysisPipelinePresentation.failureAccessibilityLabel(activeFailure, locale: locale)))
                            .accessibilityIdentifier("agent.conversation.blocked")
                    }
                    if showsConclusion {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(AgentReferencePlanCopy.planLabel)
                                .font(DesignTypography.text(.callout, weight: .semibold))
                                .foregroundStyle(DesignTokens.amber)
                                .accessibilityIdentifier("agent.conversation.plan-label")
                            Text(AgentReferencePlanCopy.disclaimer)
                                .font(DesignTypography.text(.caption, weight: .medium))
                                .foregroundStyle(DesignTokens.fg3)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("agent.conversation.disclaimer")
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(Text("参考计划说明"))
                        .accessibilityIdentifier("agent.conversation.conclusion")
                    }
                    if showsFollowUp {
                        AgentFollowUpTranscript(
                            turns: followUpTurns,
                            streamingText: followUpStreaming,
                            showsPeerNotice: showsPeerNotice,
                            remainingSuggestions: remainingSuggestions,
                            isStreaming: isFollowUpStreaming,
                            onAsk: {
                                askFollowUp(
                                    AgentFollowUpPresentation.text($0, locale: locale),
                                    suggestion: $0
                                )
                            },
                            onRetry: retryFollowUp,
                            onSettings: {
                                settingsRecovery.begin(.followUp)
                                showsAgentSettings = true
                            }
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .frame(width: proxy.size.width, alignment: .leading)
            }
            .background(DesignTokens.bg)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
                AgentFollowUpInputBar(
                draft: $followUpDraft,
                isEnabled: followUpComposerEnabled,
                placeholder: followUpComposerEnabled || showsFollowUp ? "继续追问" : "分析进行中",
                onSubmit: submitFollowUpDraft
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(0)
        .accessibilityIdentifier("agent.conversation.page")
        .task(id: security.id) {
            await startAnalysis()
        }
        .onDisappear {
            cancelInFlight()
            Task { await analysisSession.invalidate() }
        }
        .sheet(isPresented: $showsAgentSettings) {
            SmartAnalysisSettingsView()
                .environmentObject(agentSettings)
        }
        .onChange(of: showsAgentSettings) { _, isPresented in
            guard !isPresented else { return }
            let action = settingsRecovery.dismiss(
                settings: agentSettings.coreSettings(),
                providerKind: agentSettings.providerKind,
                hasCredential: modelServiceCredentialIsReady
            )
            switch action {
            case .none:
                // A failed repair still retires the old actor, but the sent
                // question, error and consumed suggestions remain visible.
                retireFollowUpSessionPreservingTranscript()
            case .restartBaseAnalysis:
                resetFollowUpState()
                Task { await startAnalysis() }
            case .resumeFollowUp:
                // Follow-up recovery must not restart the base analysis. The
                // next question constructs a session from repaired settings.
                retireFollowUpSessionPreservingTranscript()
                makeFailedFollowUpsRetryableAfterSettingsRepair()
            }
        }
    }

    private var showsFollowUp: Bool {
        activeFailure == nil && (showsConclusion || noPlan != nil)
    }

    private var activeFailure: AgentAnalysisFailure? {
        for step in AgentAnalysisPipelineStep.allCases.reversed() {
            if case .failure(let failure) = pipelineProgress.status(for: step).detail {
                return failure
            }
        }
        return nil
    }

    private var followUpComposerEnabled: Bool {
        showsFollowUp && !isFollowUpStreaming
    }

    private var remainingSuggestions: [AgentFollowUpSuggestion] {
        AgentFollowUpSuggestion.allCases.filter { !askedSuggestionIDs.contains($0.id) }
    }

    /// The diagnosis is the headline product answer, so it leads with a large
    /// direction-coloured verdict rather than three equal-weight text lines.
    private func diagnosisBlock(_ model: AgentStage1DiagnosisModel) -> some View {
        let directionColor = AgentStage1DiagnosisPresentation.directionColor(model.direction)
        return VStack(alignment: .leading, spacing: 10) {
            Text("阶段一诊断结果")
                .font(DesignTypography.text(.subheadline, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)

            Text(verbatim: AgentStage1DiagnosisPresentation.direction(model.direction, locale: locale))
                .font(DesignTypography.text(.title3, weight: .bold))
                .foregroundStyle(directionColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("agent.conversation.diagnosis.direction")

            AppHairlineDivider()

            diagnosisRow(
                "周期",
                value: AgentStage1DiagnosisPresentation.cycle(model.cyclePosition, locale: locale),
                identifier: "agent.conversation.diagnosis.cycle"
            )
            if let phase = model.marketPhase {
                diagnosisRow(
                    "阶段",
                    value: AgentStage1DiagnosisPresentation.phase(phase, locale: locale),
                    identifier: "agent.conversation.diagnosis.phase"
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(directionColor.opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: AgentStage1DiagnosisPresentation.accessibilityLabel(model, locale: locale)))
        .accessibilityIdentifier("agent.conversation.diagnosis")
    }

    private func diagnosisRow(_ label: LocalizedStringKey, value: String, identifier: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(DesignTypography.text(.caption, weight: .regular))
                .foregroundStyle(DesignTokens.fg2)
            Spacer(minLength: 8)
            Text(verbatim: value)
                .font(DesignTypography.text(.callout, weight: .medium))
                .foregroundStyle(DesignTokens.fg)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(identifier)
    }

    private var rewriteBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("程序改写")
                .font(DesignTypography.text(.callout, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            ForEach(Array(rewrites.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 2) {
                    if item.before.isEmpty && item.after.isEmpty {
                            Text(verbatim: AgentNoPlanPresentation.rewriteField(item.field, locale: locale))
                            .font(DesignTypography.number(.caption, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                    } else {
                        Text(verbatim: String(
                            format: AgentViewsSemanticLocalizer.localized("字段 %@：%@ 改为 %@", locale: locale), locale: locale,
                            AgentNoPlanPresentation.rewriteField(item.field, locale: locale),
                            AgentNoPlanPresentation.rewriteValue(item.before, field: item.field, market: security.market, locale: locale),
                            AgentNoPlanPresentation.rewriteValue(item.after, field: item.field, market: security.market, locale: locale)
                        ))
                            .font(DesignTypography.number(.caption, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                    }
                    Text(verbatim: AgentNoPlanPresentation.rewriteReason(item.reason, locale: locale))
                        .font(DesignTypography.text(.caption, weight: .regular))
                        .foregroundStyle(DesignTokens.fg3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("agent.rewrite.row.\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: String(
            format: AgentViewsSemanticLocalizer.localized("程序改写，共 %lld 项", locale: locale), locale: locale,
            Int64(rewrites.count)
        )))
        .accessibilityIdentifier("agent.rewrite.list")
    }

    private var modelServiceCredentialIsReady: Bool {
#if DEBUG
        if AgentUITestFixtures.isEnabled { return true }
#endif
        return agentSettings.credentialStatus.exists
    }

    @MainActor
    private func startAnalysis() async {
        let retry = retryArtifacts
        cancelInFlight()
        let generation = await analysisSession.beginVisit()
        runGeneration = generation
        pipelineProgress = .fresh()
        deterministicSummary = nil
        showsConclusion = false
        noPlan = nil
        analysisResult = nil
        isAnalysisStreaming = false
        diagnosis = nil
        rewrites = []
        stage2RawResponse = nil
        if retry == nil {
            retainedSnapshot = nil
            retainedOutcome = nil
        }
        basisModel = nil
        basisExpanded = false
        resetFollowUpState()
        // Keep the artifact available to runAnalysis until the retry finishes.

        let task = analysisLifecycle.start { [self] token in
            await runAnalysis(generation: generation, token: token)
        }
        analysisTask = task
        await task.value
    }

    @MainActor
    private func retryAnalysis(at step: AgentAnalysisPipelineStep) {
        let boundary: AgentAnalysisRetryBoundary
        switch step {
        case .configuration: return
        case .dailyKline: boundary = .dailyKline
        case .localFeatures: boundary = .dailyKline
        case .stage1: boundary = .stage1
        case .stage2: boundary = .stage2
        }
        guard boundary.isRetryable else { return }
        let snapshot = retainedSnapshot
        retryArtifacts = AgentAnalysisRetryArtifacts(
            boundary: boundary,
            snapshot: snapshot,
            closedBarCount: snapshot?.closedBars.count,
            diagnostics: pipelineProgress.diagnostics,
            acceptedStage1: retainedOutcome?.stage1
        )
        Task { await startAnalysis() }
    }

    @MainActor
    private func runAnalysis(generation: Int, token: CancelToken) async {
        let retry = retryArtifacts
        let core = agentSettings.coreSettings()
        let lifecycle = analysisLifecycle
        let callbacks = StreamCallbacks(
            onEvent: { event in
                guard lifecycle.accepts(token) else { return }
                Task { @MainActor in
                    guard lifecycle.accepts(token) else { return }
                    apply(event, generation: generation)
                }
            },
            onContentToken: { stage, chunk in
                guard stage == .stage2 else { return }
                guard lifecycle.accepts(token) else { return }
                Task { @MainActor in
                    guard generation == runGeneration,
                          lifecycle.accepts(token) else { return }
                    // Stage-2 tokens are JSON, not readable prose. They are used
                    // only as a liveness signal for the progress line.
                    _ = chunk
                    isAnalysisStreaming = true
                }
            },
            onRoundRecorded: { round in
                Task { @MainActor in
                    guard generation == runGeneration,
                          round.stage == .stage2,
                          lifecycle.accepts(token) else { return }
                    stage2RawResponse = round.rawResponse
                }
            }
        )
        let result = await AgentAnalysisRunner.run(
            settings: core,
            cancel: token,
            callbacks: callbacks,
            load: {
                return try await AgentSnapshotLoader.load(
                    security: security,
                    repository: settings.repository,
                    dataSourceKind: settings.dataSourceKind
                )
            },
            makeClient: {
                let client = AgentStreamingClientFactory.make(
                    providerKind: agentSettings.providerKind,
                    security: security
                )
                if retry?.boundary == .stage2, let stage1 = retry?.acceptedStage1 {
                    return AgentStage2RetryClient(wrapped: client, stage1: stage1)
                }
                return client
            },
            readiness: AgentModelServiceReadiness(
                settings: core,
                providerKind: agentSettings.providerKind,
                hasCredential: modelServiceCredentialIsReady
            ),
            retainedArtifacts: retry,
            session: analysisSession,
            generation: generation,
            onProgress: { next in
                Task { @MainActor in
                    guard generation == runGeneration,
                          lifecycle.accepts(token) else { return }
                    pipelineProgress = next
                }
            },
            onLocalFeatures: { snapshot in
                Task { @MainActor in
                    guard generation == runGeneration,
                          lifecycle.accepts(token) else { return }
                    // Capture the validated snapshot at the generation-safe
                    // local-feature seam. Model-boundary retries can now
                    // reuse it without touching the Repository.
                    retainedSnapshot = snapshot
                    deterministicSummary = AgentDeterministicSummary.make(snapshot: snapshot)
                }
            }
        )
        guard generation == runGeneration else { return }
        if token.isCancelled || Task.isCancelled {
            applyCancellation(generation: generation)
            return
        }
        guard analysisLifecycle.accepts(token) else { return }
        switch result {
        case .failed:
            break
        case .cancelled:
            applyCancellation(generation: generation)
        case .finished(_, let outcome):
            apply(outcome, generation: generation)
        case .locallyCompleted(_, let snapshot):
            retainedSnapshot = snapshot
            deterministicSummary = AgentDeterministicSummary.make(snapshot: snapshot)
            noPlan = nil
        }
        retryArtifacts = nil
    }

    @MainActor
    private func apply(_ event: OrchestratorEvent, generation: Int) {
        guard generation == runGeneration else { return }
        switch event {
        case .stage2Started, .stage2Retry:
            isAnalysisStreaming = true
        case .cancelled:
            applyCancellation(generation: generation)
        case .stage1Failed, .stage2Failed, .insufficientData:
            isAnalysisStreaming = false
        default:
            break
        }
    }

    @MainActor
    private func apply(_ outcome: AnalysisOutcome, generation: Int) {
        guard generation == runGeneration else { return }
        if outcome.terminalStatus?.rawValue == "cancelled" {
            applyCancellation(generation: generation)
            return
        }
        retainedOutcome = outcome
        retainedSnapshot = outcome.snapshot
        if let snapshot = outcome.snapshot {
            deterministicSummary = AgentDeterministicSummary.make(snapshot: snapshot)
        }
        if let snapshot = outcome.snapshot {
            basisModel = AgentBasisProjection.make(snapshot: snapshot, outcome: outcome)
        } else {
            basisModel = nil
        }
        isAnalysisStreaming = false
        analysisResult = AgentAnalysisResultPresentation.result(from: outcome)
        diagnosis = AgentNoPlanPresentation.diagnosis(from: outcome)
        rewrites = AgentNoPlanPresentation.rewrites(
            stage2Raw: stage2RawResponse,
            outcome: outcome
        )
        if let card = AgentNoPlanPresentation.card(outcome: outcome) {
            noPlan = card
            showsConclusion = false
            return
        }
        if AgentNoPlanPresentation.showsConclusionBadge(outcome: outcome) {
            showsConclusion = true
            return
        }
    }

    @MainActor
    private func applyCancellation(generation: Int) {
        guard generation == runGeneration else { return }
        showsConclusion = false
        noPlan = nil
        analysisResult = nil
        isAnalysisStreaming = false
        retainedSnapshot = nil
        deterministicSummary = nil
        retainedOutcome = nil
        basisModel = nil
        basisExpanded = false
        resetFollowUpState()
    }

    private func cancelInFlight() {
        runGeneration += 1
        analysisLifecycle.onDisappear()
        analysisTask?.cancel()
        analysisTask = nil
        cancelFollowUp()
    }

    private func resetFollowUpState() {
        cancelFollowUp()
        askedSuggestionIDs = []
        followUpDraft = ""
        followUpTurns = []
        followUpStreaming = ""
        followUpSession = nil
        showsPeerNotice = false
        isFollowUpStreaming = false
    }

    private func retireFollowUpSessionPreservingTranscript() {
        cancelFollowUp()
        followUpStreaming = ""
        followUpSession = nil
        isFollowUpStreaming = false
    }

    private func makeFailedFollowUpsRetryableAfterSettingsRepair() {
        followUpTurns = AgentFollowUpTranscriptRecovery.makeSettingsFailuresRetryable(followUpTurns)
    }

    private func cancelFollowUp() {
        followUpGeneration += 1
        followUpLifecycle.cancel()
        followUpTask?.cancel()
        followUpTask = nil
        isFollowUpStreaming = false
    }

    private func submitFollowUpDraft() {
        let text = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isFollowUpStreaming else { return }
        followUpDraft = ""
        askFollowUp(text)
    }

    private func askFollowUp(
        _ text: String,
        suggestion selectedSuggestion: AgentFollowUpSuggestion? = nil
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, showsFollowUp, !isFollowUpStreaming else { return }
        let suggestion = selectedSuggestion ?? AgentFollowUpPresentation.matchingSuggestion(trimmed, locale: locale)
        if let suggestion {
            askedSuggestionIDs.insert(suggestion.id)
        }
        let isPeer = suggestion?.isPeerComparison == true
            || AgentFollowUpSemantics.isPeerComparison(trimmed)
        if isPeer { showsPeerNotice = true }

        sendFollowUp(trimmed, isPeer: isPeer)
    }

    private func retryFollowUp(_ turnID: String) {
        guard !isFollowUpStreaming,
              let index = followUpTurns.firstIndex(where: { $0.id == turnID }) else { return }
        let turn = followUpTurns[index]
        guard turn.failure?.recovery == .retry else { return }
        followUpTurns[index].failure = nil
        followUpTurns[index].assistantText = ""
        sendFollowUp(turn.userText, isPeer: turn.isPeerComparison, existingTurnIndex: index)
    }

    private func sendFollowUp(
        _ trimmed: String,
        isPeer: Bool,
        existingTurnIndex: Int? = nil
    ) {
        guard !trimmed.isEmpty, showsFollowUp, !isFollowUpStreaming else { return }

        followUpGeneration += 1
        let generation = followUpGeneration
        followUpStreaming = ""
        isFollowUpStreaming = true
        let turnIndex: Int
        if let existingTurnIndex {
            turnIndex = existingTurnIndex
        } else {
            followUpTurns.append(
                AgentFollowUpTurn(
                    // A visit-local ordinal keeps VoiceOver/UI-test identifiers
                    // stable while preserving one turn identity for retry.
                    id: "turn-\(followUpTurns.count + 1)",
                    userText: trimmed,
                    assistantText: "",
                    isPeerComparison: isPeer
                )
            )
            turnIndex = followUpTurns.count - 1
        }
        let session = existingOrNewFollowUpSession()
        let lifecycle = followUpLifecycle
        let task = followUpLifecycle.start { [self] token in
            do {
                let reply = try await session.send(
                    userText: trimmed,
                    cancel: token,
                    onReasoning: { _ in },
                    onContent: { chunk in
                        guard lifecycle.accepts(token) else { return }
                        Task { @MainActor in
                            guard generation == self.followUpGeneration,
                                  lifecycle.accepts(token) else { return }
                            followUpStreaming += chunk
                        }
                    }
                )
                guard generation == self.followUpGeneration,
                      lifecycle.accepts(token) else { return }
                if followUpTurns.indices.contains(turnIndex) {
                    followUpTurns[turnIndex].assistantText = reply.reply
                    followUpTurns[turnIndex].failure = nil
                }
                followUpStreaming = ""
                isFollowUpStreaming = false
            } catch is CancellationError {
                guard generation == self.followUpGeneration,
                      lifecycle.accepts(token) else { return }
                isFollowUpStreaming = false
            } catch LLMError.cancelled {
                guard generation == self.followUpGeneration,
                      lifecycle.accepts(token) else { return }
                isFollowUpStreaming = false
            } catch {
                guard generation == self.followUpGeneration,
                      lifecycle.accepts(token) else { return }
                if followUpTurns.indices.contains(turnIndex),
                   let failure = AgentFollowUpFailure.classify(error) {
                    followUpTurns[turnIndex].failure = failure
                }
                followUpStreaming = ""
                isFollowUpStreaming = false
            }
        }
        followUpTask = task
    }

    private func existingOrNewFollowUpSession() -> AgentFollowUpSession {
        if let followUpSession { return followUpSession }
        let session = AgentFollowUpSessionFactory.live.make(
            record: AgentFollowUpRecord.make(
                security: security,
                settings: agentSettings.coreSettings(),
                outcome: retainedOutcome
            ),
            sourceSnapshot: retainedSnapshot,
            settings: agentSettings.coreSettings(),
            sourceRunID: retainedOutcome?.runID,
            providerKind: agentSettings.providerKind,
            security: security
        )
        followUpSession = session
        return session
    }
}
