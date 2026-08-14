import SwiftUI

/// Compact settings root. Diagnostic and privacy utilities intentionally live one
/// level deeper so the main list stays aligned with the redesign's information hierarchy.
struct MeView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agentSettings: AgentSettingsStore
    @State private var showCacheCleared = false
    @State private var cacheEntryCount = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 22) {
                    SettingsSection(title: "显示", identifier: "display") {
                        SettingsNavigationRow(
                            icon: "circle.lefthalf.filled",
                            title: "外观",
                            value: settings.appAppearance.titleKey,
                            identifier: "appearance"
                        ) {
                            SettingsChoiceView(
                                options: AppAppearance.allCases,
                                selection: Binding(
                                    get: { settings.appAppearance },
                                    set: { settings.appAppearance = $0 }
                                ),
                                title: "外观",
                                identifier: "appearance",
                                label: { $0.titleKey }
                            )
                        }
                        SettingsNavigationRow(
                            icon: "globe",
                            title: "语言",
                            value: settings.appLanguage.titleKey,
                            identifier: "language"
                        ) {
                            SettingsChoiceView(
                                options: AppLanguage.allCases,
                                selection: Binding(
                                    get: { settings.appLanguage },
                                    set: { settings.appLanguage = $0 }
                                ),
                                title: "语言",
                                identifier: "language",
                                label: { $0.titleKey }
                            )
                        }
                        SettingsNavigationRow(
                            icon: "arrow.up.arrow.down",
                            title: "涨跌颜色",
                            value: settings.gainLossConvention.titleKey,
                            identifier: "gain-loss-colors"
                        ) {
                            SettingsChoiceView(
                                options: GainLossConvention.allCases,
                                selection: Binding(
                                    get: { settings.gainLossConvention },
                                    set: { settings.gainLossConvention = $0 }
                                ),
                                title: "涨跌颜色",
                                identifier: "gain-loss-colors",
                                label: { $0.titleKey }
                            )
                        }
                    } footer: {
                        Text("外观、界面语言与涨跌配色只改变显示方式，不改变行情数值。")
                    }

                    SettingsSection(title: "数据源", identifier: "data-source") {
                        SettingsNavigationRow(
                            icon: "point.3.connected.trianglepath.dotted",
                            title: "数据源",
                            value: settings.dataSourceKind.displayName,
                            identifier: "data-source"
                        ) {
                            SettingsChoiceView(
                                options: DataSourceKind.allCases,
                                selection: Binding(
                                    get: { settings.dataSourceKind },
                                    set: { settings.dataSourceKind = $0 }
                                ),
                                title: "数据源",
                                identifier: "data-source",
                                label: { $0.displayName }
                            )
                        }
                        SettingsNavigationRow(
                            icon: "arrow.clockwise",
                            title: "自动刷新",
                            value: refreshInterval.titleKey,
                            identifier: "refresh"
                        ) {
                            SettingsChoiceView(
                                options: RefreshInterval.allCases,
                                selection: Binding(
                                    get: { refreshInterval },
                                    set: { settings.refreshInterval = $0.rawValue }
                                ),
                                title: "自动刷新",
                                identifier: "refresh",
                                label: { $0.titleKey }
                            )
                        }
                        SettingsNavigationRow(
                            icon: "rectangle.stack.badge.questionmark",
                            title: "无源功能目录",
                            value: "查看",
                            identifier: "unsupported"
                        ) {
                            UnsupportedCatalogView()
                        }
                    } footer: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(settings.dataSourceKind.footnote)
                            Text("自动刷新使用公开数据源定时轮询；无公开来源的能力会在目录中明确说明。")
                        }
                    }

                    SettingsSection(title: "智能分析", identifier: "smart-analysis") {
                        SettingsNavigationRow(
                            icon: "sparkles",
                            title: "智能分析",
                            value: LocalizedStringKey(agentSettings.providerKind.displayName),
                            identifier: "smart-analysis"
                        ) {
                            SmartAnalysisSettingsView()
                        }
                    } footer: {
                        Text("服务商、模型与决策档位只影响智能分析；API Key 保存在本机钥匙串，不进入偏好设置、日志或诊断导出，也不会同步到 iCloud 或设备备份。")
                    }

                    SettingsSection(title: "隐私与诊断", identifier: "privacy-diagnostics") {
                        SettingsNavigationRow(
                            icon: "doc.text.magnifyingglass",
                            title: "数据来源与限制",
                            value: "查看",
                            identifier: "limitations"
                        ) {
                            DataLimitationsView()
                        }
                        SettingsActionRow(
                            icon: "trash",
                            title: "清理缓存",
                            value: LocalizedStringKey("\(cacheEntryCount) 个缓存项目"),
                            identifier: "cache"
                        ) {
                            Task {
                                await ResponseCache.shared.clearAll()
                                await AgentCacheMaintenance.clearUserCaches()
                                cacheEntryCount = 0
                                showCacheCleared = true
                                AppPrivacyLogger.notice("user cleared response cache")
                            }
                        }
                    } footer: {
                        Text("查看公开数据的时效与隐私边界；清理缓存会移除已保存的行情响应、失败记录与智能分析留痕。")
                    }

                    SettingsSection(title: "关于", identifier: "about") {
                        SettingsNavigationRow(
                            icon: "info.circle",
                            title: "版本",
                            value: LocalizedStringKey(version),
                            identifier: "version"
                        ) {
                            VersionInfoView(version: version)
                        }
                    } footer: {
                        Text("版本信息用于诊断与支持；本应用仅供学习参考，不构成投资建议。")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .accessibilityIdentifier("settings.list")
            .background(DesignTokens.bg)
            .alert("响应缓存", isPresented: $showCacheCleared) {
                Button("好", role: .cancel) {}
            } message: {
                Text("缓存已清理")
            }
            .task { await refreshCacheOccupancy() }
            .appRootChrome(section: .settings)
        }
    }

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var refreshInterval: RefreshInterval {
        RefreshInterval(rawValue: settings.refreshInterval) ?? .fifteenSeconds
    }

    private func refreshCacheOccupancy() async {
        cacheEntryCount = await ResponseCache.shared.diagnosticCounts().entries
    }
}

struct SettingsSection<Content: View, Footer: View>: View {
    let title: LocalizedStringKey
    let identifier: String
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    init(
        title: LocalizedStringKey,
        identifier: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.identifier = identifier
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DesignTypography.text(size: 11, weight: .semibold))
                .tracking(1.1)
                .foregroundStyle(DesignTokens.fg3)
                .textCase(.uppercase)
                .accessibilityIdentifier("settings.group.\(identifier)")
            VStack(spacing: 0) { content }
                .background(DesignTokens.panel)
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(DesignTokens.line, lineWidth: 0.5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            footer
                .font(DesignTypography.text(size: 11))
                .foregroundStyle(DesignTokens.fg3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SettingsNavigationRow<Destination: View>: View {
    let icon: String
    let title: LocalizedStringKey
    let value: LocalizedStringKey
    let identifier: String
    @ViewBuilder let destination: Destination

    init(
        icon: String,
        title: LocalizedStringKey,
        value: LocalizedStringKey,
        identifier: String,
        @ViewBuilder destination: () -> Destination
    ) {
        self.icon = icon
        self.title = title
        self.value = value
        self.identifier = identifier
        self.destination = destination()
    }

    var body: some View {
        NavigationLink { destination } label: {
            SettingsRowLabel(icon: icon, title: title, value: value)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
        .accessibilityIdentifier("settings.row.\(identifier)")
    }
}

struct SettingsActionRow: View {
    let icon: String
    let title: LocalizedStringKey
    let value: LocalizedStringKey
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRowLabel(icon: icon, title: title, value: value)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
        .accessibilityIdentifier("settings.row.\(identifier)")
    }
}

struct SettingsRowLabel: View {
    let icon: String
    let title: LocalizedStringKey
    let value: LocalizedStringKey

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
            Spacer(minLength: 8)
            Text(value)
                .font(DesignTypography.text(size: 12))
                .foregroundStyle(DesignTokens.fg2)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(DesignTypography.text(size: 10, weight: .semibold))
                .foregroundStyle(DesignTokens.fg3)
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 13)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(DesignTokens.line).frame(height: 0.5).padding(.leading, 47)
        }
    }
}

struct SettingsChoiceView<Option: Identifiable & Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: LocalizedStringKey
    let identifier: String
    let label: (Option) -> LocalizedStringKey

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(options) { option in
                    Button {
                        selection = option
                    } label: {
                        HStack {
                            Text(label(option))
                                .font(DesignTypography.text(size: 14, weight: .medium))
                                .foregroundStyle(DesignTokens.fg)
                            Spacer()
                            if option == selection {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(DesignTokens.acc)
                            }
                        }
                        .frame(minHeight: 48)
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DesignTokens.line).frame(height: 0.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(option == selection ? Text("已选择") : Text(verbatim: ""))
                    .accessibilityIdentifier("settings.choice.\(identifier).\(option.id)")
                }
            }
            .background(DesignTokens.panel)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(16)
        }
        .background(DesignTokens.bg)
        .appDetailChrome(title: Text(title), subtitle: Text("设置"), identifier: identifier)
    }
}

private struct VersionInfoView: View {
    let version: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Nine finance")
                    .font(DesignTypography.text(.title2, weight: .bold))
                    .foregroundStyle(DesignTokens.fg)
                Text(version)
                    .font(DesignTypography.number(.body, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg2)
                Text("行情数据来自公开接口，仅供学习参考，不构成投资建议。")
                    .font(DesignTypography.text(.footnote))
                    .foregroundStyle(DesignTokens.fg3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(DesignTokens.bg)
        .appDetailChrome(title: Text("版本"), subtitle: Text("设置"), identifier: "version")
    }
}

// MARK: - 数据源说明

struct DataSourceNotesView: View {
    private struct Row: Identifiable {
        let id: Int
        let feature: LocalizedStringKey
        let status: LocalizedStringKey
        let ok: Bool?
    }

    private let rows: [Row] = [
        Row(id: 1, feature: "行情快照 / 分时 / K线", status: "东财 + 腾讯 + Yahoo 三源互备", ok: true),
        Row(id: 2, feature: "五日分时 / 分钟K / 复权", status: "东财 + 腾讯（美股五日走 Yahoo）", ok: true),
        Row(id: 3, feature: "五档盘口（沪深A）", status: "新浪 + 腾讯源（东财延迟主机不提供）", ok: true),
        Row(id: 4, feature: "逐笔明细 / 排行 / 板块", status: "仅东财源", ok: true),
        Row(id: 5, feature: "涨跌统计 / 打板股池(涨停/炸板/跌停/强势)", status: "东财源", ok: true),
        Row(id: 6, feature: "龙虎榜 / 主力资金流 / 可转债", status: "东财源", ok: true),
        Row(id: 7, feature: "F10：概况", status: "东财源（公开概况）", ok: true),
        Row(id: 8, feature: "资讯频道(7×24/要闻/公司/环球/策略)", status: "东财源（五个公开频道）", ok: true),
        Row(id: 10, feature: "新股日历", status: "东财源", ok: true),
        Row(id: 11, feature: "港股/美股五档", status: "❌ 需 L2 行情，无公开数据源", ok: false),
        Row(id: 12, feature: "十档 / 千档 / 逐笔委托 (L2)", status: "❌ 交易所付费数据，无公开数据源", ok: false),
        Row(id: 13, feature: "TCP/MQTT 实时推送", status: "❌ 公开数据源均为拉取式，改为轮询", ok: false),
        Row(id: 14, feature: "资金流 DDX/DDY/BBD 指标", status: "❌ 厂商专有指标，无公开数据源", ok: false),
        Row(id: 15, feature: "财联社 VIP/风口资讯", status: "❌ 付费内容，以东财频道替代", ok: false),
        Row(id: 16, feature: "个股公告 / 研报列表", status: "❌ 无稳定公开接口", ok: false),
        Row(id: 17, feature: "财务报表全表 / 龙虎榜营业部明细", status: "❌ 仅提供列表级公开字段", ok: false),
        Row(id: 18, feature: "期权 T 型报价 / 期货", status: "❌ 无公开数据源", ok: false),
        Row(id: 19, feature: "沪伦通 CDR/GDR / 要约收购", status: "❌ 无公开数据源", ok: false),
        Row(id: 20, feature: "次新股连板统计", status: "❌ 无直接公开源", ok: false),
        Row(id: 21, feature: "路演 / 董秘问答", status: "❌ 需平台授权，无公开数据源", ok: false),
    ]

    var body: some View {
        List {
            Section {
                Text("公开数据源为尽力实时，可能延迟；仅供个人学习参考，不构成投资建议。每条行情在详情页展示实际来源、观测/接收时间与新鲜度。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("数据来源限制说明"))
            }

            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: row.ok == true ? "checkmark.circle.fill" : (row.ok == false ? "xmark.circle" : "clock"))
                                .foregroundStyle(row.ok == true ? DesignTokens.acc : (row.ok == false ? DesignTokens.fg2 : DesignTokens.amber))
                                .font(.caption)
                            Text(row.feature).font(.subheadline)
                        }
                        Text(row.status)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 20)
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("公开数据源能力覆盖情况")
            } footer: {
                Text("数据源：东方财富公开网页接口、腾讯财经、Yahoo Finance、新浪窄能力回退。TradingView 无官方公开 REST API，未采用。完整映射见 README 与 docs/DATA_SOURCES.md。无源条目可在「无源功能目录」查看字段级说明。")
            }

            Section {
                NavigationLink("打开无源功能目录") {
                    UnsupportedCatalogView()
                }
            }
        }
        .appDetailChrome(
            title: Text("数据源说明"),
            subtitle: Text("设置"),
            identifier: "data-sources"
        )
    }
}

struct UnsupportedCatalogView: View {
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                Text("下列能力因缺少可靠免费公开数据源而不可用。目录只说明缺失与替代方向，不展示模拟行情。")
                    .font(DesignTypography.text(.footnote))
                    .foregroundStyle(DesignTokens.fg2)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(UnsupportedCapabilityCategory.allCases) { category in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(LocalizedStringKey(category.title))
                            .font(DesignTypography.text(size: 11, weight: .semibold))
                            .tracking(1.1)
                            .foregroundStyle(DesignTokens.fg3)
                        VStack(spacing: 0) {
                            ForEach(UnsupportedCapabilityCatalog.entries(in: category)) { entry in
                                NavigationLink {
                                    UnsupportedCapabilityDetailView(entry: entry)
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.purpose)
                                                .font(DesignTypography.text(size: 13, weight: .medium))
                                                .foregroundStyle(DesignTokens.fg)
                                            Text(entry.capabilityLabels.prefix(3).joined(separator: " · "))
                                                .font(DesignTypography.number(size: 10))
                                                .foregroundStyle(DesignTokens.fg3)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        Image(systemName: "chevron.right")
                                            .font(DesignTypography.text(size: 10, weight: .semibold))
                                            .foregroundStyle(DesignTokens.fg3)
                                    }
                                    .frame(minHeight: 50)
                                    .padding(.horizontal, 13)
                                    .contentShape(Rectangle())
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(DesignTokens.line).frame(height: 0.5)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(LocalizedStringKey(entry.purpose)))
                                .accessibilityValue(Text(entry.capabilityLabels.prefix(3).joined(separator: " · ")))
                                .accessibilityIdentifier("unsupported.row.\(entry.id)")
                            }
                        }
                        .background(DesignTokens.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .padding(16)
        }
        .background(DesignTokens.bg)
        .appDetailChrome(
            title: Text("无源功能目录"),
            subtitle: Text("设置"),
            identifier: "unsupported-catalog"
        )
    }
}

struct UnsupportedCapabilityDetailView: View {
    let entry: UnsupportedCapabilityEntry

    var body: some View {
        List {
            Section("能力标签") {
                ForEach(entry.capabilityLabels, id: \.self) { name in
                    Text(name)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                }
            }
            Section("功能目的") {
                Text(entry.purpose)
            }
            Section("所需字段") {
                ForEach(entry.requiredFields, id: \.self) { Text($0) }
            }
            Section("缺失字段") {
                ForEach(entry.missingFields, id: \.self) { Text($0) }
            }
            Section("缺失原因") {
                Text(entry.reason)
            }
            Section("可能替代来源") {
                ForEach(entry.possibleAlternatives, id: \.self) { Text($0) }
            }
            Section {
                Text("说明不含 URL、主机、鉴权、证书、密钥、内部服务名或完整请求样本。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .appDetailChrome(
            title: Text(entry.category.title),
            subtitle: Text("无源功能目录"),
            identifier: "unsupported-detail"
        )
    }
}

struct DataLimitationsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var paperAccount: PaperTradingAccount
    @State private var confirmsPaperReset = false
    @State private var paperResetMessage: String?
    @State private var diagnosticText: String?
    @State private var isPreparingDiagnostics = false

    var body: some View {
        List {
            Section {
                Button {
                    Task {
                        isPreparingDiagnostics = true
                        let report = await DiagnosticReportBuilder.makeFromApp(settings: settings)
                        diagnosticText = report.redactedText()
                        isPreparingDiagnostics = false
                    }
                } label: {
                    HStack {
                        Image(systemName: "doc.text.magnifyingglass")
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(DesignTokens.acc)
                        Text("导出诊断摘要")
                        Spacer()
                        if isPreparingDiagnostics {
                            ProgressView()
                        } else {
                            Image(systemName: "chevron.right")
                                .foregroundStyle(DesignTokens.fg3)
                        }
                    }
                }
                .disabled(isPreparingDiagnostics)
                .accessibilityIdentifier("settings.row.diagnostics-export")

                if let diagnosticText {
                    ShareLink(item: diagnosticText, subject: Text("Nine finance diagnostics")) {
                        Label("分享脱敏诊断", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("settings.row.diagnostics-share")
                }

                NavigationLink {
                    PrivacyRulesView()
                } label: {
                    Label("隐私说明", systemImage: "hand.raised")
                }
                .accessibilityIdentifier("settings.row.privacy")

                Button("重置模拟账户", role: .destructive) {
                    confirmsPaperReset = true
                }
                .accessibilityIdentifier("settings.paper.reset")
            } header: {
                Text("隐私与诊断工具")
            } footer: {
                Text("诊断摘要经过脱敏，不包含 URL、响应正文、自选列表或设备标识；模拟账户重置只影响本机数据。")
            }

            Section("尽力实时") {
                Text("应用通过 HTTPS 轮询公开网页接口，不能等同交易所授权实时行情。A 股目标约五秒刷新；港股与美股公开源可能延迟约十五分钟，并在详情页标注。")
            }
            Section("延迟与过期") {
                Text("每条快照显示实际来源、观测时间、接收时间，以及实时/延迟/过期/离线状态。过期缓存不得伪装为实时结果。")
            }
            Section("个人参考") {
                Text("数据仅供个人学习与研究参考，不构成投资建议，亦不保证完整、及时或适于任何特定用途。")
            }
            Section("无第三方跟踪") {
                Text("应用不包含第三方分析、广告、崩溃上报或行为跟踪 SDK。网络仅使用 HTTPS 与标准证书校验。")
            }
            Section("模拟账户") {
                Text("模拟账户仅保存在本机文档目录，不接入任何券商交易通道。重置会永久删除全部模拟持仓、委托、成交与净值记录，并恢复 100 万元初始资金。")
                if let paperResetMessage {
                    Text(paperResetMessage)
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.amber)
                        .accessibilityIdentifier("settings.paper.reset.error")
                }
            }
        }
        .alert("确认重置模拟账户？", isPresented: $confirmsPaperReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) {
                do {
                    try paperAccount.reset()
                    paperResetMessage = nil
                } catch {
                    paperResetMessage = error.localizedDescription
                }
            }
        } message: {
            Text("此操作无法撤销。全部模拟交易记录会被删除，并恢复 100 万元初始资金。")
        }
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .appDetailChrome(
            title: Text("数据来源与限制"),
            subtitle: Text("设置"),
            identifier: "data-limitations"
        )
    }
}

struct PrivacyRulesView: View {
    var body: some View {
        List {
            Section("日志脱敏") {
                Text("本地日志使用系统 Logger，并对消息做隐私标记。不记录完整 URL、响应正文、完整自选列表、设备标识、Cookie 或鉴权材料。")
            }
            Section("诊断导出") {
                Text("导出内容仅含应用版本、生成时间、数据源模式、缓存计数、Provider 健康与粗粒度错误类别（network/timeout/parse/unsupported 等）。")
            }
            Section("文档与夹具") {
                Text("产品能力矩阵与数据源说明只登记提供方名称与能力，不保存主机、路径、参数、证书或密钥。测试夹具仅保留最小字段。")
            }
            Section("传输安全") {
                Text("全部网络请求必须使用 HTTPS 与系统默认证书校验；不存在全局 ATS 放行或证书绕过。")
            }
        }
        .appDetailChrome(
            title: Text("隐私说明"),
            subtitle: Text("设置"),
            identifier: "privacy"
        )
    }
}
