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
    @State private var diagnosis: AgentStage1DiagnosisModel?
    @State private var rewrites: [AgentProgramRewrite] = []
    @State private var stage2RawResponse: String?
    @State private var retainedSnapshot: AnalysisSnapshot?
    @State private var retainedOutcome: AnalysisOutcome?
    @State private var basisModel: AgentBasisDisclosureModel?
    @State private var basisExpanded = false
    @State private var pageWidth: CGFloat = 0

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
        .accessibilityIdentifier("agent.conversation.page")
        .task(id: security.id) {
            await startAnalysis()
        }
        .onDisappear {
            cancelInFlight()
        }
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

    @MainActor
    private func startAnalysis() async {
        cancelInFlight()
        runGeneration += 1
        let generation = runGeneration
        let token = CancelToken()
        cancelToken = token
        litSteps = []
        klineCount = nil
        streamText = ""
        blockedMessage = nil
        showsConclusion = false
        statusMessage = nil
        noPlan = nil
        diagnosis = nil
        rewrites = []
        stage2RawResponse = nil
        retainedSnapshot = nil
        retainedOutcome = nil
        basisModel = nil
        basisExpanded = false

        let task = Task { @MainActor in
            await runAnalysis(generation: generation, token: token)
        }
        analysisTask = task
        await task.value
    }

    @MainActor
    private func runAnalysis(generation: Int, token: CancelToken) async {
        do {
            let loaded = try await AgentSnapshotLoader.load(
                security: security,
                repository: settings.repository,
                dataSourceKind: settings.dataSourceKind
            )
            guard generation == runGeneration, !token.isCancelled, !Task.isCancelled else {
                applyCancellation(generation: generation)
                return
            }
            if case .eligible(_, let closedBarCount) = loaded {
                klineCount = closedBarCount
                litSteps.insert(.kline)
            }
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
            let result = await AgentAnalysisPipeline.run(
                loaded: loaded,
                settings: agentSettings.coreSettings(),
                cancel: token,
                callbacks: callbacks,
                makeClient: {
                    AgentStreamingClientFactory.make(
                        providerKind: agentSettings.providerKind,
                        security: security
                    )
                }
            )
            guard generation == runGeneration else { return }
            if token.isCancelled || Task.isCancelled {
                applyCancellation(generation: generation)
                return
            }
            switch result {
            case .ineligible(let outcome):
                noPlan = AgentNoPlanPresentation.card(quality: outcome)
            case .failed(let message):
                blockedMessage = message
            case .finished(_, let outcome):
                apply(outcome, generation: generation)
            }
        } catch is CancellationError {
            applyCancellation(generation: generation)
        } catch {
            guard generation == runGeneration else { return }
            if token.isCancelled || Task.isCancelled {
                applyCancellation(generation: generation)
            } else {
                blockedMessage = error.localizedDescription
            }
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
        retainedSnapshot = nil
        retainedOutcome = nil
        basisModel = nil
        basisExpanded = false
    }

    private func cancelInFlight() {
        runGeneration += 1
        cancelToken.cancel()
        analysisTask?.cancel()
        analysisTask = nil
    }
}

private struct AgentConversationPageWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
