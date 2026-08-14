import SwiftUI

struct SmartAnalysisSettingsView: View {
    @EnvironmentObject private var store: AgentSettingsStore
    @State private var baseURLDraft = ""
    @State private var modelDraft = ""
    @State private var hasSyncedDrafts = false
    @State private var apiKeySheet: AgentAPIKeySheetIdentity?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 22) {
                SettingsSection(title: "服务商", identifier: "smart-analysis-provider") {
                    SettingsNavigationRow(
                        icon: "building.2",
                        title: "服务商",
                        value: LocalizedStringKey(store.providerKind.displayName),
                        identifier: "smart-analysis.provider"
                    ) {
                        SettingsChoiceView(
                            options: AgentSettingsProviderOptions.all,
                            selection: Binding(
                                get: { store.providerKind },
                                set: { store.selectProvider($0) }
                            ),
                            title: "服务商",
                            identifier: "smart-analysis.provider",
                            label: { LocalizedStringKey($0.displayName) }
                        )
                    }
                    SettingsTextFieldRow(
                        icon: "link",
                        title: "基址",
                        placeholder: "请输入 HTTPS 基址",
                        text: baseURLBinding,
                        identifier: "smart-analysis.base-url",
                        keyboard: .URL
                    )
                } footer: {
                    VStack(alignment: .leading, spacing: 5) {
                        if store.providerKind == .claude {
                            Text("官方 Anthropic 端点暂不支持。请填写 HTTPS 的 OpenAI 兼容网关地址。")
                                .accessibilityIdentifier("settings.note.smart-analysis.claude-gateway")
                        } else if store.providerKind == .generic {
                            Text("请填写 HTTPS 基址")
                                .accessibilityIdentifier("settings.note.smart-analysis.generic-gateway")
                        }
                        if let reason = displayedBaseURLReason {
                            Text(LocalizedStringKey(reason))
                                .foregroundStyle(DesignTokens.amber)
                                .accessibilityIdentifier("settings.note.smart-analysis.base-url.reason")
                        }
                    }
                }

                SettingsSection(title: "模型", identifier: "smart-analysis-model") {
                    if modelOptions.isEmpty {
                        SettingsTextFieldRow(
                            icon: "cpu",
                            title: "模型",
                            placeholder: "请输入模型名",
                            text: modelBinding,
                            identifier: "smart-analysis.model",
                            keyboard: .asciiCapable,
                            contentType: nil
                        )
                    } else {
                        SettingsNavigationRow(
                            icon: "cpu",
                            title: "模型",
                            value: LocalizedStringKey(store.model.isEmpty ? "未设置" : store.model),
                            identifier: "smart-analysis.model"
                        ) {
                            SettingsChoiceView(
                                options: modelOptions,
                                selection: Binding(
                                    get: { AgentModelChoice(name: store.model) },
                                    set: { store.selectModel($0.name) }
                                ),
                                title: "模型",
                                identifier: "smart-analysis.model",
                                label: { LocalizedStringKey($0.name) }
                            )
                        }
                    }
                    SettingsActionRow(
                        icon: "arrow.clockwise",
                        title: "刷新模型列表",
                        value: LocalizedStringKey(store.isRefreshingModels ? "刷新中" : "刷新"),
                        identifier: "smart-analysis.refresh-models"
                    ) {
                        Task { await store.refreshModels() }
                    }
                } footer: {
                    if let failure = store.modelRefreshFailure, !failure.isEmpty {
                        AgentSettingsFailureText.localized(failure)
                            .foregroundStyle(DesignTokens.amber)
                            .accessibilityIdentifier("settings.note.smart-analysis.refresh-failure")
                    }
                }

                SettingsSection(title: "决策档位", identifier: "smart-analysis-stance") {
                    SettingsNavigationRow(
                        icon: "gauge.with.dots.needle.67percent",
                        title: "决策档位",
                        value: LocalizedStringKey(store.decisionStance.label),
                        identifier: "smart-analysis.stance"
                    ) {
                        SettingsChoiceView(
                            options: Array(DecisionStance.allCases),
                            selection: Binding(
                                get: { store.decisionStance },
                                set: { store.selectDecisionStance($0) }
                            ),
                            title: "决策档位",
                            identifier: "smart-analysis.stance",
                            label: { LocalizedStringKey($0.label) }
                        )
                    }
                } footer: {
                    EmptyView()
                }

                SettingsSection(title: "API Key", identifier: "smart-analysis-api-key") {
                    SettingsActionRow(
                        icon: "key",
                        title: "API Key",
                        value: LocalizedStringKey(store.credentialStatus.displayValue),
                        identifier: "smart-analysis.api-key"
                    ) {
                        store.clearAPIKeySaveFailure()
                        store.reloadCredentialStatus()
                        apiKeySheet = AgentAPIKeySheetIdentity()
                    }
                    if store.credentialStatus.exists {
                        SettingsActionRow(
                            icon: "trash",
                            title: "删除 API Key",
                            value: "删除",
                            identifier: "smart-analysis.api-key.delete"
                        ) {
                            store.deleteAPIKey()
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 5) {
                        if let failure = store.credentialFailure, !failure.isEmpty {
                            Text(LocalizedStringKey(failure))
                                .foregroundStyle(DesignTokens.amber)
                                .accessibilityIdentifier("settings.note.smart-analysis.api-key.delete-failure")
                        }
                        Text("API Key 保存在本机钥匙串（仅在设备解锁时可访问、仅限本机、不同步 iCloud 与备份）。不会写入偏好设置，也不会进入日志或诊断导出。")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .accessibilityIdentifier("settings.detail.smart-analysis")
        .background(DesignTokens.bg)
        .appDetailChrome(title: Text("智能分析"), subtitle: Text("设置"), identifier: "smart-analysis")
        .sheet(item: $apiKeySheet) { identity in
            AgentAPIKeySheetView(identity: identity)
                .id(identity.id)
                .environmentObject(store)
        }
        .onAppear {
            syncDrafts()
            store.reloadCredentialStatus()
        }
        .onChange(of: store.providerKind, initial: true) { _, _ in
            syncDrafts()
        }
        .onChange(of: store.baseURL, initial: true) { _, newValue in
            if !hasSyncedDrafts || baseURLDraft != newValue {
                baseURLDraft = newValue
                hasSyncedDrafts = true
            }
        }
    }

    private var modelOptions: [AgentModelChoice] {
        var names = store.displayedModels
        if !store.model.isEmpty, !names.contains(store.model) {
            names.insert(store.model, at: 0)
        }
        return names.map(AgentModelChoice.init(name:))
    }

    private var baseURLBinding: Binding<String> {
        Binding(
            get: { hasSyncedDrafts ? baseURLDraft : store.baseURL },
            set: { newValue in
                baseURLDraft = newValue
                hasSyncedDrafts = true
                store.setBaseURL(newValue)
            }
        )
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { hasSyncedDrafts ? modelDraft : store.model },
            set: { newValue in
                modelDraft = newValue
                hasSyncedDrafts = true
                store.selectModel(newValue)
            }
        )
    }

    private var displayedBaseURLReason: String? {
        let candidate = hasSyncedDrafts ? baseURLDraft : store.baseURL
        switch AgentEndpointURL.validate(candidate, provider: store.providerKind) {
        case .accepted, .emptyPending:
            return nil
        case .rejected(let reason):
            return reason
        }
    }

    private func syncDrafts() {
        baseURLDraft = store.baseURL
        modelDraft = store.model
        hasSyncedDrafts = true
    }
}

enum AgentSettingsFailureText {
    static func localized(_ message: String) -> Text {
        let refreshPrefix = "刷新失败：HTTP "
        if message.hasPrefix(refreshPrefix), let status = Int(message.dropFirst(refreshPrefix.count)) {
            return Text("刷新失败：HTTP \(status)")
        }
        let testPrefix = "测试连接失败：HTTP "
        if message.hasPrefix(testPrefix), let status = Int(message.dropFirst(testPrefix.count)) {
            return Text("测试连接失败：HTTP \(status)")
        }
        return Text(LocalizedStringKey(message))
    }
}

private struct AgentModelChoice: Identifiable, Hashable {
    var id: String { name }
    let name: String
}

private struct SettingsTextFieldRow: View {
    let icon: String
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    @Binding var text: String
    let identifier: String
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType? = .URL

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .symbolRenderingMode(.monochrome)
                .font(DesignTypography.text(size: 15, weight: .medium))
                .foregroundStyle(DesignTokens.acc)
                .frame(width: 22)
            Text(title)
                .font(DesignTypography.text(size: 14, weight: .medium))
                .foregroundStyle(DesignTokens.fg)
            TextField(placeholder, text: $text)
                .font(DesignTypography.number(size: 12))
                .foregroundStyle(DesignTokens.fg2)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .textContentType(contentType)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text(text))
                .accessibilityIdentifier("settings.field.\(identifier)")
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 13)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(DesignTokens.line).frame(height: 0.5).padding(.leading, 47)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.row.\(identifier)")
    }
}
