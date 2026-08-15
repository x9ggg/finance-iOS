import SwiftUI

enum AgentOutboundPayloadPresentation {
    static func noSendReason(
        _ reason: AgentOutboundPayloadNoSendReason,
        locale: Locale = .current
    ) -> String {
        switch reason {
        case .insufficientSample:
            return AgentViewsSemanticLocalizer.localized(
                "本次不会发送模型请求 / 样本不足", locale: locale
            )
        case .technical(let failure):
            switch failure {
            case .network:
                return AgentViewsSemanticLocalizer.localized("网络请求未能完成", locale: locale)
            case .decode:
                return AgentViewsSemanticLocalizer.localized("刷新失败：响应无法解析", locale: locale)
            case .empty:
                return AgentViewsSemanticLocalizer.localized("没有可用 K 线", locale: locale)
            case .unsupported:
                return AgentViewsSemanticLocalizer.localized("当前数据源不支持所需日 K 数据", locale: locale)
            case .allSources, .unknown:
                return AgentViewsSemanticLocalizer.localized("加载失败", locale: locale)
            case .cancelled:
                return AgentViewsSemanticLocalizer.localized("分析已取消", locale: locale)
            }
        }
    }

    static func endpointFailure(
        _ failure: AgentOutboundPayloadEndpointFailure,
        locale: Locale = .current
    ) -> String {
        switch failure {
        case .missingHTTPSBase:
            return AgentViewsSemanticLocalizer.localized("请先填写 HTTPS 基址", locale: locale)
        case .invalidBaseURL:
            return AgentViewsSemanticLocalizer.localized("模型服务地址无效", locale: locale)
        }
    }
}

struct AgentOutboundConfirmationView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore

    let security: SecurityID
    let name: String
    let onConfirm: () -> Void

    @State private var payload: AgentOutboundPayloadPreview?
    @State private var payloadGeneration = 0
    @State private var showsPayload = false
    @State private var payloadError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("首次分析前请确认以下出境范围。确认后不会再次询问。")
                    .font(DesignTypography.text(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)

                categoryBlock(title: "本次将发送", identifier: "agent.confirm.sent") {
                    labeledLine("该股日 K 的开高低收与成交量")
                    labeledLine("本地计算的指标与几何特征表")
                    labeledLine("程序判定节点")
                    labeledLine("本地策略语料")
                }

                categoryBlock(title: "本次不会发送", identifier: "agent.confirm.not-sent") {
                    labeledLine("自选列表")
                    labeledLine("持仓")
                    labeledLine("账户资金")
                    labeledLine("设备标识")
                    labeledLine("其他股票")
                    labeledLine("密钥仅用作鉴权头，不会写入请求体")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("接收方")
                        .font(DesignTypography.text(size: 12, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg2)
                    Text(recipientText)
                        .font(DesignTypography.number(size: 12, weight: .medium))
                        .foregroundStyle(DesignTokens.fg)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("agent.confirm.recipient")

                Button("查看本次将发送的完整内容") {
                    showsPayload = true
                    Task { await loadPayload() }
                }
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.acc)
                .frame(minHeight: 44)
                .accessibilityIdentifier("agent.confirm.view-payload")

                if showsPayload {
                    payloadBlock
                }

                Button(action: onConfirm) {
                    Text("确认并继续")
                        .font(DesignTypography.text(size: 14, weight: .bold))
                        .foregroundStyle(DesignTokens.accInk)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(DesignTokens.acc)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("agent.confirm.accept")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(DesignTokens.bg)
        .accessibilityIdentifier("agent.confirm.page")
    }

    @ViewBuilder
    private var payloadBlock: some View {
        if let payload {
            switch payload {
            case .willSend(_, let messages):
                Text(AgentOutboundPayloadBuilder.formattedPayload(messages))
                    .font(DesignTypography.number(size: 11, weight: .regular))
                    .foregroundStyle(DesignTokens.fg2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("agent.confirm.payload")
            case .willNotSend(_, let reason):
                Text(verbatim: AgentOutboundPayloadPresentation.noSendReason(reason, locale: locale))
                    .font(DesignTypography.text(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .accessibilityIdentifier("agent.confirm.payload")
            case .endpointRejected(let reason):
                Text(verbatim: AgentOutboundPayloadPresentation.endpointFailure(reason, locale: locale))
                    .font(DesignTypography.text(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .accessibilityIdentifier("agent.confirm.payload")
            }
        } else if let payloadError {
            Text(payloadError)
                .font(DesignTypography.text(size: 12, weight: .medium))
                .foregroundStyle(DesignTokens.amber)
                .accessibilityIdentifier("agent.confirm.payload")
        } else {
            ProgressView()
                .tint(DesignTokens.acc)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("agent.confirm.payload")
        }
    }

    private var recipientText: String {
        switch AgentEndpointURL.validate(agentSettings.baseURL, provider: agentSettings.providerKind) {
        case .accepted(let url):
            return url.absoluteString
        case .emptyPending:
            return AgentOutboundPayloadPresentation.endpointFailure(
                .missingHTTPSBase, locale: locale
            )
        case .rejected:
            return AgentOutboundPayloadPresentation.endpointFailure(
                .invalidBaseURL, locale: locale
            )
        }
    }

    private func categoryBlock<Content: View>(
        title: LocalizedStringKey,
        identifier: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
            content()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private func labeledLine(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(DesignTypography.text(size: 12, weight: .medium))
            .foregroundStyle(DesignTokens.fg2)
    }

    private func loadPayload() async {
        payloadGeneration += 1
        let generation = payloadGeneration
        payload = nil
        payloadError = nil
        do {
            let preview = try await AgentOutboundPayloadBuilder.preview(
                security: security,
                repository: settings.repository,
                dataSourceKind: settings.dataSourceKind,
                settings: agentSettings.coreSettings(),
                providerKind: agentSettings.providerKind,
                baseURL: agentSettings.baseURL
            )
            guard generation == payloadGeneration else { return }
            payload = preview
        } catch is CancellationError {
            return
        } catch {
            guard generation == payloadGeneration else { return }
            payloadError = error.localizedDescription
        }
    }
}
