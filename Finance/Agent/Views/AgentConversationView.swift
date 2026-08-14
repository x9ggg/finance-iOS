import SwiftUI

struct AgentAnalysisFlowView: View {
    let security: SecurityID
    let name: String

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
        .appDetailChrome(
            title: Text(confirmed ? LocalizedStringKey(name) : "数据出境确认"),
            subtitle: Text(security.code),
            identifier: confirmed ? "agent-conversation" : "agent-confirm"
        )
    }
}

private enum AgentPipelineStep: String {
    case kline
    case stage1
    case stage2
}

struct AgentConversationView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore

    let security: SecurityID
    let name: String

    @State private var cancelToken = CancelToken()
    @State private var analysisTask: Task<Void, Never>?
    @State private var runGeneration = 0
    @State private var litSteps: Set<AgentPipelineStep> = []
    @State private var klineCount: Int?
    @State private var streamText = ""
    @State private var blockedMessage: String?
    @State private var showsConclusion = false
    @State private var statusMessage: String?
    @State private var noPlan: AgentNoPlanCardModel?
    @State private var qualityOutcome: DataQualityNoPlanOutcome?
    @State private var diagnosis: AgentStage1DiagnosisModel?
    @State private var rewrites: [AgentProgramRewrite] = []
    @State private var stage2RawResponse: String?
    @State private var retainedSnapshot: AnalysisSnapshot?
    @State private var retainedOutcome: AnalysisOutcome?
    @State private var basisModel: AgentBasisDisclosureModel?
    @State private var basisExpanded = false
    @State private var pageWidth: CGFloat = 0
    @State private var askedSuggestionIDs: Set<String> = []
    @State private var followUpDraft = ""
    @State private var followUpTurns: [AgentFollowUpTurn] = []
    @State private var followUpStreaming = ""
    @State private var followUpGeneration = 0
    @State private var followUpTask: Task<Void, Never>?
    @State private var followUpSession: AgentFollowUpSession?
    @State private var followUpCancel = CancelToken()
    @State private var showsPeerNotice = false
    @State private var isFollowUpStreaming = false
    @State private var analysisSession = AgentAnalysisRunSession()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pipeline
                if let basisModel {
                    AgentBasisDisclosureView(
                        model: basisModel,
                        contentWidth: max(pageWidth - 32, 0),
                        isExpanded: $basisExpanded
                    )
                }
                if !streamText.isEmpty {
                    Text(streamText)
                        .font(DesignTypography.text(size: 13, weight: .regular))
                        .foregroundStyle(DesignTokens.fg)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("agent.conversation.stream")
                }
                if let diagnosis {
                    diagnosisBlock(diagnosis)
                }
                if let noPlan {
                    AgentNoPlanCard(model: noPlan)
                }
                if !rewrites.isEmpty {
                    rewriteBlock
                }
                if let blockedMessage {
                    Text(LocalizedStringKey(blockedMessage))
                        .font(DesignTypography.text(size: 13, weight: .medium))
                        .foregroundStyle(DesignTokens.amber)
                        .accessibilityIdentifier("agent.conversation.blocked")
                }
                if let statusMessage, blockedMessage == nil, noPlan == nil, !showsConclusion {
                    Text(LocalizedStringKey(statusMessage))
                        .font(DesignTypography.text(size: 12, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
                if showsConclusion {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AgentReferencePlanCopy.planLabel)
                            .font(DesignTypography.text(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.amber)
                            .accessibilityIdentifier("agent.conversation.plan-label")
                        Text(AgentReferencePlanCopy.disclaimer)
                            .font(DesignTypography.text(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("agent.conversation.disclaimer")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("agent.conversation.conclusion")
                }
                if showsFollowUp {
                    AgentFollowUpTranscript(
                        turns: followUpTurns,
                        streamingText: followUpStreaming,
                        showsPeerNotice: showsPeerNotice,
                        remainingSuggestions: remainingSuggestions,
                        isStreaming: isFollowUpStreaming,
                        onAsk: { askFollowUp($0.text) }
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(width: pageWidth > 0 ? pageWidth : nil, alignment: .leading)
        }
        .background(DesignTokens.bg)
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: AgentConversationPageWidthKey.self, value: geo.size.width)
            }
        }
        .onPreferenceChange(AgentConversationPageWidthKey.self) { pageWidth = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsFollowUp {
                AgentFollowUpInputBar(
                    draft: $followUpDraft,
                    isEnabled: !isFollowUpStreaming,
                    onSubmit: submitFollowUpDraft
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.conversation.page")
        .task(id: security.id) {
            await startAnalysis()
        }
        .onDisappear {
            cancelInFlight()
            Task { await analysisSession.invalidate() }
        }
    }

    private var showsFollowUp: Bool {
        blockedMessage == nil && (showsConclusion || noPlan != nil)
    }

    private var remainingSuggestions: [AgentFollowUpSuggestion] {
        AgentFollowUpSuggestion.allCases.filter { !askedSuggestionIDs.contains($0.id) }
    }

    private var pipeline: some View {
        VStack(alignment: .leading, spacing: 8) {
            pipelineRow(
                step: .kline,
                title: "拉取 K 线",
                detail: klineCount.map { String(localized: "已取 \($0) 根") }
            )
            pipelineRow(step: .stage1, title: "阶段一诊断", detail: nil)
            pipelineRow(step: .stage2, title: "阶段二决策", detail: nil)
        }
        .accessibilityIdentifier("agent.pipeline")
    }

    private func diagnosisBlock(_ model: AgentStage1DiagnosisModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("阶段一诊断结果")
                .font(DesignTypography.text(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            if !model.cyclePosition.isEmpty {
                Text(String(format: String(localized: "周期 %@"), model.cyclePosition))
                    .font(DesignTypography.number(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.fg)
            }
            if !model.direction.isEmpty {
                Text(String(format: String(localized: "方向 %@"), model.direction))
                    .font(DesignTypography.number(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.fg)
            }
            if let phase = model.marketPhase, !phase.isEmpty {
                Text(String(format: String(localized: "阶段 %@"), phase))
                    .font(DesignTypography.number(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.fg)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.conversation.diagnosis")
    }

    private var rewriteBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("程序改写")
                .font(DesignTypography.text(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            ForEach(Array(rewrites.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 2) {
                    if item.before.isEmpty && item.after.isEmpty {
                        Text(item.field)
                            .font(DesignTypography.number(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                    } else {
                        Text("\(item.field): \(item.before) → \(item.after)")
                            .font(DesignTypography.number(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.fg)
                    }
                    Text(item.reason)
                        .font(DesignTypography.text(size: 11, weight: .regular))
                        .foregroundStyle(DesignTokens.fg3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("agent.rewrite.row.\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.rewrite.list")
    }

    private func pipelineRow(step: AgentPipelineStep, title: LocalizedStringKey, detail: String?) -> some View {
        let lit = litSteps.contains(step)
        return HStack {
            Circle()
                .fill(lit ? DesignTokens.acc : DesignTokens.raised)
                .frame(width: 8, height: 8)
            Text(title)
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(lit ? DesignTokens.fg : DesignTokens.fg3)
            Spacer()
            if let detail {
                Text(detail)
                    .font(DesignTypography.number(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("agent.pipeline.\(step.rawValue)")
    }

    private var modelServiceCredentialIsReady: Bool {
#if DEBUG
        if AgentUITestFixtures.isEnabled { return true }
#endif
        return agentSettings.credentialStatus.exists
    }

    @MainActor
    private func startAnalysis() async {
        cancelInFlight()
        let generation = await analysisSession.beginVisit()
        runGeneration = generation
        let token = CancelToken()
        cancelToken = token
        litSteps = []
        klineCount = nil
        streamText = ""
        blockedMessage = nil
        showsConclusion = false
        statusMessage = nil
        noPlan = nil
        qualityOutcome = nil
        diagnosis = nil
        rewrites = []
        stage2RawResponse = nil
        retainedSnapshot = nil
        retainedOutcome = nil
        basisModel = nil
        basisExpanded = false
        resetFollowUpState()

        let task = Task { @MainActor in
            await runAnalysis(generation: generation, token: token)
        }
        analysisTask = task
        await task.value
    }

    @MainActor
    private func runAnalysis(generation: Int, token: CancelToken) async {
        let core = agentSettings.coreSettings()
        let callbacks = StreamCallbacks(
            onEvent: { event in
                Task { @MainActor in
                    apply(event, generation: generation)
                }
            },
            onContentToken: { stage, chunk in
                guard stage == .stage2 else { return }
                Task { @MainActor in
                    guard generation == runGeneration, !token.isCancelled else { return }
                    streamText += chunk
                }
            },
            onRoundRecorded: { round in
                Task { @MainActor in
                    guard generation == runGeneration, round.stage == .stage2 else { return }
                    stage2RawResponse = round.rawResponse
                }
            }
        )
        let result = await AgentCachedAnalysisRunner.run(
            security: security,
            settings: core,
            cache: .shared,
            cancel: token,
            callbacks: callbacks,
            load: {
                let loaded = try await AgentSnapshotLoader.load(
                    security: security,
                    repository: settings.repository,
                    dataSourceKind: settings.dataSourceKind
                )
                if case .eligible(_, let closedBarCount, _) = loaded {
                    await MainActor.run {
                        guard generation == runGeneration else { return }
                        klineCount = closedBarCount
                        litSteps.insert(.kline)
                    }
                }
                return loaded
            },
            makeClient: {
                AgentStreamingClientFactory.make(
                    providerKind: agentSettings.providerKind,
                    security: security
                )
            },
            readiness: AgentModelServiceReadiness(
                settings: core,
                providerKind: agentSettings.providerKind,
                hasCredential: modelServiceCredentialIsReady
            ),
            session: analysisSession,
            generation: generation
        )
        guard generation == runGeneration else { return }
        if token.isCancelled || Task.isCancelled {
            applyCancellation(generation: generation)
            return
        }
        switch result {
        case .failed(let message):
            blockedMessage = message
        case .finished(_, let outcome):
            apply(outcome, generation: generation)
        case .locallyCompleted(let count, let snapshot):
            klineCount = count
            retainedSnapshot = snapshot
            qualityOutcome = nil
            noPlan = nil
        }
    }

    @MainActor
    private func apply(_ event: OrchestratorEvent, generation: Int) {
        guard generation == runGeneration else { return }
        switch event {
        case .stage1Started:
            litSteps.insert(.stage1)
        case .stage1Done:
            litSteps.insert(.stage1)
        case .stage2Started:
            litSteps.insert(.stage2)
            streamText = ""
        case .stage2Retry:
            streamText = ""
        case .stage2Done:
            litSteps.insert(.stage2)
        case .cancelled:
            applyCancellation(generation: generation)
        case .stage1Failed(let message), .stage2Failed(let message), .insufficientData(let message):
            statusMessage = message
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
            basisModel = AgentBasisDisclosure.make(snapshot: snapshot, outcome: outcome)
        } else {
            basisModel = nil
        }
        diagnosis = AgentNoPlanPresentation.diagnosis(from: outcome)
        rewrites = AgentNoPlanPresentation.rewrites(
            stage2Raw: stage2RawResponse,
            outcome: outcome
        )
        if let card = AgentNoPlanPresentation.card(outcome: outcome) {
            noPlan = card
            showsConclusion = false
            statusMessage = nil
            return
        }
        if AgentNoPlanPresentation.showsConclusionBadge(outcome: outcome) {
            showsConclusion = true
            statusMessage = nil
            return
        }
        if let message = outcome.errorMessage, !message.isEmpty {
            statusMessage = message
        }
    }

    @MainActor
    private func applyCancellation(generation: Int) {
        guard generation == runGeneration else { return }
        statusMessage = "分析已取消"
        showsConclusion = false
        noPlan = nil
        qualityOutcome = nil
        retainedSnapshot = nil
        retainedOutcome = nil
        basisModel = nil
        basisExpanded = false
        resetFollowUpState()
    }

    private func cancelInFlight() {
        runGeneration += 1
        cancelToken.cancel()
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

    private func cancelFollowUp() {
        followUpGeneration += 1
        followUpCancel.cancel()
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

    private func askFollowUp(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, showsFollowUp, !isFollowUpStreaming else { return }
        if let suggestion = AgentFollowUpCopy.matchingSuggestion(trimmed) {
            askedSuggestionIDs.insert(suggestion.id)
        }
        let isPeer = AgentFollowUpCopy.isPeerComparison(trimmed)
        if isPeer { showsPeerNotice = true }

        followUpGeneration += 1
        let generation = followUpGeneration
        followUpCancel.cancel()
        let token = CancelToken()
        followUpCancel = token
        followUpStreaming = ""
        isFollowUpStreaming = true
        followUpTurns.append(
            AgentFollowUpTurn(
                id: UUID().uuidString,
                userText: trimmed,
                assistantText: "",
                isPeerComparison: isPeer
            )
        )
        let turnIndex = followUpTurns.count - 1
        let session = existingOrNewFollowUpSession()
        let task = Task { @MainActor in
            do {
                let reply = try await session.send(
                    userText: trimmed,
                    cancel: token,
                    onReasoning: { _ in },
                    onContent: { chunk in
                        Task { @MainActor in
                            guard generation == followUpGeneration else { return }
                            followUpStreaming += chunk
                        }
                    }
                )
                guard generation == followUpGeneration else { return }
                if followUpTurns.indices.contains(turnIndex) {
                    followUpTurns[turnIndex].assistantText = reply.reply
                }
                followUpStreaming = ""
                isFollowUpStreaming = false
            } catch is CancellationError {
                guard generation == followUpGeneration else { return }
                isFollowUpStreaming = false
            } catch LLMError.cancelled {
                guard generation == followUpGeneration else { return }
                isFollowUpStreaming = false
            } catch {
                guard generation == followUpGeneration else { return }
                if followUpTurns.indices.contains(turnIndex) {
                    followUpTurns[turnIndex].assistantText = error.localizedDescription
                }
                followUpStreaming = ""
                isFollowUpStreaming = false
            }
        }
        followUpTask = task
    }

    private func existingOrNewFollowUpSession() -> AgentFollowUpSession {
        if let followUpSession { return followUpSession }
        let session = AgentFollowUpSession(
            record: AgentFollowUpRecord.make(
                security: security,
                settings: agentSettings.coreSettings(),
                outcome: retainedOutcome,
                quality: qualityOutcome
            ),
            sourceSnapshot: retainedSnapshot,
            settings: agentSettings.coreSettings(),
            sourceRunID: retainedOutcome?.runID,
            client: AgentStreamingClientFactory.make(
                providerKind: agentSettings.providerKind,
                security: security
            )
        )
        followUpSession = session
        return session
    }
}

private struct AgentConversationPageWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
