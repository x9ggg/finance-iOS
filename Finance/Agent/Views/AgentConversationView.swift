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

/// Presents one analysis-page session. Run orchestration lives in the Bridge
/// session; this view only renders read-only state and forwards user actions.
struct AgentConversationView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore

    let security: SecurityID
    let name: String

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
<<<<<<< Updated upstream
            // Every visit to the page starts a fresh analysis; the session
            // and its injected dependencies are rebuilt for a new security.
            basisExpanded = false
=======
            // Every appearance of the page starts a fresh analysis; the
            // session and its injected dependencies are rebuilt for a new
            // security. A run-level restart also resets the disclosure and
            // the composer draft, matching the pre-session behavior.
            basisExpanded = false
            followUpDraft = ""
>>>>>>> Stashed changes
            if session?.security != security {
                session = AgentAnalysisPageSession(
                    security: security,
                    dependencies: liveDependencies()
                )
            }
            await session?.start()
        }
        .onDisappear {
            session?.pageDismissed()
        }
        .sheet(isPresented: $showsAgentSettings) {
            SmartAnalysisSettingsView()
                .environmentObject(agentSettings)
        }
        .onChange(of: showsAgentSettings) { _, isPresented in
            guard !isPresented else { return }
<<<<<<< Updated upstream
            Task { await session?.finishSettingsRecovery() }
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
            if !session.progress.diagnostics.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: AgentDataQualityPresentation.continuation(
                        closedBarCount: session.progress.diagnostics.closedBarCount, locale: locale
                    ))
                    ForEach(session.progress.diagnostics.issueCodes, id: \.rawValue) { code in
                        Text(verbatim: AgentDataQualityPresentation.issue(code, locale: locale))
                    }
                }
                .font(DesignTypography.text(.caption, weight: .medium))
                .foregroundStyle(DesignTokens.amber)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: AgentDataQualityPresentation.accessibilityLabel(
                    session.progress.diagnostics, locale: locale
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
            if let analysisResult = session.analysisResult {
                AgentAnalysisResultCard(model: analysisResult, market: security.market)
            }
            if let noPlan = session.noPlan {
                AgentNoPlanCard(model: noPlan)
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
            if session.showsConclusion {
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
=======
            Task {
                let action = await session?.finishSettingsRecovery()
                if action == .restartBaseAnalysis {
                    basisExpanded = false
                    followUpDraft = ""
                }
>>>>>>> Stashed changes
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(width: contentWidth, alignment: .leading)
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
            if !session.progress.diagnostics.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: AgentDataQualityPresentation.continuation(
                        closedBarCount: session.progress.diagnostics.closedBarCount, locale: locale
                    ))
                    ForEach(session.progress.diagnostics.issueCodes, id: \.rawValue) { code in
                        Text(verbatim: AgentDataQualityPresentation.issue(code, locale: locale))
                    }
                }
                .font(DesignTypography.text(.caption, weight: .medium))
                .foregroundStyle(DesignTokens.amber)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: AgentDataQualityPresentation.accessibilityLabel(
                    session.progress.diagnostics, locale: locale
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
            if let analysisResult = session.analysisResult {
                AgentAnalysisResultCard(model: analysisResult, market: security.market)
            }
            if let noPlan = session.noPlan {
                AgentNoPlanCard(model: noPlan)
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
            if session.showsConclusion {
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

    private func submitFollowUpDraft() {
        let text = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let session, !text.isEmpty, !session.isFollowUpStreaming else { return }
        followUpDraft = ""
        session.sendFollowUp(
            text,
            suggestion: AgentFollowUpPresentation.matchingSuggestion(text, locale: locale)
        )
    }

    private func liveDependencies() -> AgentAnalysisPageSession.Dependencies {
        let security = security
        let appSettings = settings
        let agentSettings = agentSettings
        return AgentAnalysisPageSession.Dependencies(
            load: {
                try await AgentSnapshotLoader.load(
                    security: security,
                    repository: appSettings.repository,
                    dataSourceKind: appSettings.dataSourceKind
                )
            },
            makeClient: {
                AgentStreamingClientFactory.make(
                    providerKind: agentSettings.providerKind,
                    security: security
                )
            },
            coreSettings: { agentSettings.coreSettings() },
            providerKind: { agentSettings.providerKind },
            hasCredential: {
#if DEBUG
                if AgentUITestFixtures.isEnabled { return true }
#endif
                return agentSettings.credentialStatus.exists
            }
        )
    }
}
