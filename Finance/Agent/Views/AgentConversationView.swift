import SwiftUI

struct AgentAnalysisFlowView: View {
    let security: SecurityID
    let name: String

    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore
    @State private var confirmed: Bool
    @State private var reanalyzeTrigger = 0
    @State private var showsHistory = false

    init(security: SecurityID, name: String) {
        self.security = security
        self.name = name
        _confirmed = State(initialValue: AgentOutboundConfirmationStore.hasConfirmed())
    }

    var body: some View {
        Group {
            if confirmed {
                AgentConversationView(
                    security: security,
                    name: name,
                    reanalyzeTrigger: reanalyzeTrigger
                )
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
        ) {
            if confirmed {
                HStack(spacing: 4) {
                    headerActionButton(
                        systemImage: "clock.arrow.circlepath",
                        label: "分析历史",
                        identifier: "agent.conversation.history"
                    ) {
                        showsHistory = true
                    }
                    headerActionButton(
                        systemImage: "arrow.clockwise",
                        label: "重新分析",
                        identifier: "agent.conversation.reanalyze"
                    ) {
                        reanalyzeTrigger &+= 1
                    }
                }
            }
        }
        .sheet(isPresented: $showsHistory) {
            AgentHistoryListView(initialSecurityFilter: security)
                .environmentObject(settings)
        }
        // The application shell keeps dense market tables at its product size. The
        // analysis destination is long-form content and must remain usable with the
        // user's larger Dynamic Type setting.
        .dynamicTypeSize(.xSmall ... .accessibility5)
    }

    private func headerActionButton(
        systemImage: String,
        label: LocalizedStringKey,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(DesignTypography.text(size: 14, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
                .frame(width: 34, height: 34)
                .background(DesignTokens.raised)
                .clipShape(Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(identifier)
    }

    private var headerTitle: Text {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Text(verbatim: trimmed.isEmpty ? security.code : trimmed)
    }

    private var headerSubtitle: Text {
        Text(verbatim: "\(AgentViewsSemanticLocalizer.marketDisplayName(security.market, locale: locale)) · \(security.code) · \(agentSettings.model)")
    }
}

/// Presents one analysis-page session. Run orchestration lives in the Bridge
/// session; this view only renders read-only state and forwards user actions.
struct AgentConversationView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore

    let security: SecurityID
    let name: String
    var reanalyzeTrigger: Int = 0

    @State private var session: AgentAnalysisPageSession?
    @State private var basisExpanded = false
    @State private var followUpDraft = ""
    @State private var showsAgentSettings = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                if let session {
                    transcript(session, contentWidth: proxy.size.width)
                }
            }
            .scrollDismissesKeyboard(.immediately)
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
            basisExpanded = false
            followUpDraft = ""
            if let retained = AgentSessionRetentionStore.shared.retainedSession(
                for: security,
                providerKind: agentSettings.providerKind,
                matching: agentSettings.coreSettings()
            ) {
                session = retained
                return
            }
            let fresh = makeFreshSession()
            session = fresh
            await fresh.start()
        }
        .onChange(of: reanalyzeTrigger) { _, _ in
            AgentSessionRetentionStore.shared.evict(security: security)
            basisExpanded = false
            followUpDraft = ""
            session?.cancel()
            let fresh = makeFreshSession()
            session = fresh
            Task { await fresh.start() }
        }
        .onDisappear {
            if let session {
                if AgentSessionRetentionStore.shared.canRetain(session) {
                    AgentSessionRetentionStore.shared.park(
                        session,
                        providerKind: agentSettings.providerKind,
                        settings: agentSettings.coreSettings()
                    )
                } else {
                    session.cancel()
                    AgentSessionRetentionStore.shared.evict(security: security)
                }
            }
            session = nil
        }
        .sheet(isPresented: $showsAgentSettings) {
            SmartAnalysisSettingsView()
                .environmentObject(agentSettings)
        }
        .onChange(of: showsAgentSettings) { _, isPresented in
            guard !isPresented else { return }
            Task {
                let action = await session?.finishSettingsRecovery()
                if action == .restartBaseAnalysis {
                    basisExpanded = false
                    followUpDraft = ""
                }
            }
        }
    }

    private func transcript(
        _ session: AgentAnalysisPageSession,
        contentWidth: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            AgentAnalysisPipelineCard(
                progress: session.progress,
                modelName: agentSettings.model,
                onRetry: { step in
                    basisExpanded = false
                    followUpDraft = ""
                    Task { await session.retry(at: step) }
                },
                onSettings: {
                    session.beginSettingsRecovery(.baseAnalysis)
                    showsAgentSettings = true
                }
            )
            if let deterministicSummary = session.deterministicSummary {
                AgentDeterministicSummaryView(summary: deterministicSummary, market: security.market)
            }
            if !session.diagnostics.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: AgentDataQualityPresentation.continuation(
                        closedBarCount: session.diagnostics.closedBarCount, locale: locale
                    ))
                    ForEach(session.diagnostics.issueCodes, id: \.rawValue) { code in
                        Text(verbatim: AgentDataQualityPresentation.issue(code, locale: locale))
                    }
                }
                .font(DesignTypography.text(.caption, weight: .medium))
                .foregroundStyle(DesignTokens.amber)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: AgentDataQualityPresentation.accessibilityLabel(
                    session.diagnostics, locale: locale
                )))
                .accessibilityIdentifier("agent.summary.quality-diagnostic")
            }
            if let basis = session.basis {
                AgentBasisDisclosureView(
                    model: basis,
                    contentWidth: max(contentWidth - 32, 0),
                    isExpanded: $basisExpanded
                )
            }
            // Stage 2 streams a JSON contract, not prose. Showing the raw
            // tokens put an unreadable payload in the transcript, so the
            // live signal stays a progress line and the sealed result is
            // rendered as a structured card below.
            if session.isAnalysisStreaming {
                Text("正在生成分析结论")
                    .font(DesignTypography.text(.callout, weight: .regular))
                    .foregroundStyle(DesignTokens.fg2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("agent.conversation.stream")
            }
            if let diagnosis = session.diagnosis {
                diagnosisBlock(diagnosis)
            }
            // One query answers the run's conclusion; the card exclusivity the
            // imperative `if let` chain used to maintain is structural here.
            switch session.conclusion {
            case .some(.referencePlan(let result, _)):
                resultCard(result)
            case .some(.noPlan(let card, let result)):
                resultCard(result)
                AgentNoPlanCard(model: card)
            case .some(.locallyCompleted), .none:
                EmptyView()
            }
            if !session.rewrites.isEmpty {
                rewriteBlock(session.rewrites)
            }
            if let activeFailure = session.activeFailure {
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
            // The badge closes the transcript after the failure block; the
            // conclusion sum type makes it structurally impossible under a
            // No-Plan card or a local completion.
            if let conclusion = session.conclusion, conclusion.isBadged {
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
            if session.showsFollowUp {
                AgentFollowUpTranscript(
                    turns: session.followUpTurns,
                    streamingText: session.followUpStreaming,
                    showsPeerNotice: session.showsPeerNotice,
                    remainingSuggestions: session.remainingSuggestions,
                    isStreaming: session.isFollowUpStreaming,
                    onAsk: { suggestion in
                        session.sendFollowUp(
                            AgentFollowUpPresentation.text(suggestion, locale: locale),
                            suggestion: suggestion
                        )
                    },
                    onRetry: { turnID in
                        session.retry(followUpTurn: turnID)
                    },
                    onSettings: {
                        session.beginSettingsRecovery(.followUp)
                        showsAgentSettings = true
                    }
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(width: contentWidth, alignment: .leading)
    }

    private var showsFollowUp: Bool {
        session?.showsFollowUp ?? false
    }

    /// The sealed result card renders for both conclusion branches that carry
    /// a readable decision half.
    @ViewBuilder
    private func resultCard(_ result: AgentAnalysisResultModel?) -> some View {
        if let result {
            AgentAnalysisResultCard(model: result, market: security.market)
        }
    }

    private var followUpComposerEnabled: Bool {
        guard let session else { return false }
        return session.showsFollowUp && !session.isFollowUpStreaming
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

    private func rewriteBlock(_ rewrites: [AgentProgramRewrite]) -> some View {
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

    private func makeFreshSession() -> AgentAnalysisPageSession {
        AgentAnalysisPageSession(
            security: security,
            dependencies: .live(
                security: security,
                appSettings: settings,
                agentSettings: agentSettings
            )
        )
    }

    private func submitFollowUpDraft() {
        let text = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let session, !text.isEmpty, !session.isFollowUpStreaming else { return }
        followUpDraft = ""
        session.sendFollowUp(
            text,
            suggestion: AgentFollowUpPresentation.matchingSuggestion(text, locale: locale)
        )
    }
}
