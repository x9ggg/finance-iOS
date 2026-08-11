import SwiftUI

// MARK: - A-share toolkit presentation helpers

/// A compact label/value cell used by the toolkit rows. Values are only created
/// for fields the public source actually returned; the pages never manufacture
/// zeroes or placeholder dashes for missing data.
private struct ToolkitField: View {
    let label: LocalizedStringKey
    let value: String
    var color: Color = DesignTokens.fg

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(DesignTypography.text(size: 9, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
                .lineLimit(1)
            Text(verbatim: value)
                .font(DesignTypography.number(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ToolkitChip: View {
    let title: LocalizedStringKey
    let isSelected: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DesignTypography.text(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? DesignTokens.acc : DesignTokens.fg2)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? DesignTokens.accSoft : DesignTokens.bg)
                .clipShape(Capsule())
                .overlay {
                    Capsule()
                        .stroke(isSelected ? DesignTokens.acc : DesignTokens.line2, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? Text("已选择") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

private struct ToolkitProvenanceRow: View {
    let observation: SourceObservation?
    let identifier: String

    var body: some View {
        if let provenance = Format.provenance(observation) {
            HStack(spacing: 6) {
                AppSectionCaption("数据溯源")
                Spacer(minLength: 8)
                Text(verbatim: provenance)
                    .font(DesignTypography.number(size: 9, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .overlay(alignment: .bottom) { AppHairlineDivider() }
            .accessibilityIdentifier(identifier)
        }
    }
}

private func nonEmpty(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return value
}

// MARK: - 新股日历（沪深新股申购）

/// 公开源只覆盖沪深新股申购；没有公开值的字段被省略，待上市状态仍明确保留。
struct IPOCalendarView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var items: [IPOItem] = []
    @State private var loadError: Error?
    @State private var loadState: LoadPresentationState = .loading

    var body: some View {
        Group {
            if let error = loadError, items.isEmpty {
                ScrollView {
                    LoadingErrorView(error: error) { Task { await load() } }
                        .accessibilityIdentifier("load.state.\(loadState.rawValue)")
                }
            } else if loadState == .loading, items.isEmpty {
                ProgressView()
                    .tint(DesignTokens.acc)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(Text("加载中"))
                    .accessibilityIdentifier("load.state.loading")
            } else if items.isEmpty {
                DataUnavailableView(
                    message: "暂无新股申购数据",
                    hint: "公开源可能暂无待申购条目，或当前数据源不支持新股日历"
                )
                .accessibilityIdentifier("ipo.empty")
            } else {
                ipoList
            }
        }
        .background(DesignTokens.bg)
        .refreshable { await load() }
        .task(id: settings.dataSourceRaw) {
            items = []
            loadError = nil
            loadState = .loading
            await load()
        }
        .appDetailChrome(
            title: Text("新股日历"),
            subtitle: Text("市场"),
            identifier: "ipo"
        )
    }

    private var ipoList: some View {
        List {
            ToolkitProvenanceRow(
                observation: items.first?.observation,
                identifier: "ipo.provenance"
            )
            .listRowInsets(EdgeInsets())
            .listRowBackground(DesignTokens.bg)
            .listRowSeparator(.hidden)

            ForEach(items) { item in
                ipoRow(item)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(DesignTokens.bg)
                    .listRowSeparator(.hidden)
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .accessibilityIdentifier("ipo.list")
    }

    private func ipoRow(_ item: IPOItem) -> some View {
        let pendingListing = nonEmpty(item.listingDate) == nil
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(item.name)
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                Text(verbatim: item.code)
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                if let market = nonEmpty(item.market) {
                    Text(verbatim: market)
                        .font(DesignTypography.text(size: 9, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(DesignTokens.raised)
                        .clipShape(Capsule())
                }
                Spacer(minLength: 6)
                if pendingListing {
                    Text("待上市")
                        .font(DesignTypography.text(size: 9, weight: .semibold))
                        .foregroundStyle(DesignTokens.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(DesignTokens.amber.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 10) {
                if let applyDate = nonEmpty(item.applyDate) {
                    ToolkitField(label: "申购日", value: applyDate)
                }
                if let issuePrice = item.issuePrice, issuePrice > 0 {
                    ToolkitField(
                        label: "发行价",
                        value: Format.ratio(issuePrice, decimals: 2)
                    )
                } else if pendingListing {
                    // “待定” is the existing business meaning for an IPO whose
                    // price has not been announced; it is not a fabricated quote.
                    ToolkitField(label: "发行价", value: String(localized: "待定"), color: DesignTokens.amber)
                }
                if let lotRate = item.lotRate, lotRate > 0 {
                    ToolkitField(
                        label: "中签率",
                        value: Format.ratio(lotRate, decimals: 4) + "%"
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(item.name), \(item.code)"))
        .accessibilityValue(Text(ipoAccessibilityValue(item)))
        .accessibilityIdentifier("ipo.row.\(item.code)")
    }

    private func ipoAccessibilityValue(_ item: IPOItem) -> String {
        let pendingListing = nonEmpty(item.listingDate) == nil
        var values: [String] = []
        if let market = nonEmpty(item.market) { values.append(market) }
        if let applyDate = nonEmpty(item.applyDate) { values.append("\(String(localized: "申购日")) \(applyDate)") }
        if let price = item.issuePrice, price > 0 { values.append("\(String(localized: "发行价")) \(Format.ratio(price, decimals: 2))") }
        if let rate = item.lotRate, rate > 0 { values.append("\(String(localized: "中签率")) \(Format.ratio(rate, decimals: 4))%") }
        if pendingListing { values.append(String(localized: "待上市")) }
        return values.joined(separator: ", ")
    }

    private func load() async {
        let hadExisting = !items.isEmpty
        let result: Result<[IPOItem], Error>
        do {
            result = .success(try await settings.repository.ipoCalendar())
        } catch {
            result = .failure(error)
        }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let fetched):
            items = fetched
            loadError = nil
            loadState = fetched.isEmpty
                ? .cached
                : LoadPresentationState.resolve(
                    hasValue: true,
                    isLoading: false,
                    observation: fetched.first?.observation,
                    error: nil
                )
        case .failure(let error):
            if !hadExisting { items = [] }
            loadError = error
            loadState = LoadPresentationState.resolve(
                hasValue: hadExisting,
                isLoading: false,
                observation: items.first?.observation,
                error: error
            )
        }
    }
}

// MARK: - 打板雷达（涨停 / 炸板 / 跌停 / 强势股池）

struct LimitUpView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var kind: StockPoolKind = .limitUp
    @State private var items: [LimitUpItem] = []
    @State private var loadError: Error?
    @State private var loadState: LoadPresentationState = .loading

    var body: some View {
        VStack(spacing: 0) {
            poolChips
            AppHairlineDivider()
            poolContent
        }
        .background(DesignTokens.bg)
        .refreshable { await load() }
        .task(id: "\(kind.rawValue)-\(settings.dataSourceRaw)") {
            // Clearing before the request is intentional: a chip switch must
            // never leave rows from the previous pool visible while loading.
            items = []
            loadError = nil
            loadState = .loading
            await load()
        }
        .appDetailChrome(
            title: Text("打板雷达"),
            subtitle: Text("市场"),
            identifier: "limit-up"
        )
    }

    private var poolChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(StockPoolKind.allCases) { candidate in
                    ToolkitChip(
                        title: LocalizedStringKey(candidate.rawValue),
                        isSelected: candidate == kind,
                        identifier: "pool.kind.\(poolIdentifier(candidate))"
                    ) {
                        guard kind != candidate else { return }
                        kind = candidate
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .accessibilityIdentifier("pool.kind")
    }

    @ViewBuilder
    private var poolContent: some View {
        if let error = loadError, items.isEmpty {
            ScrollView {
                LoadingErrorView(error: error) { Task { await load() } }
                    .accessibilityIdentifier("load.state.\(loadState.rawValue)")
            }
        } else if loadState == .loading, items.isEmpty {
            ProgressView()
                .tint(DesignTokens.acc)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(Text("加载中"))
                .accessibilityIdentifier("load.state.loading")
        } else if items.isEmpty {
            DataUnavailableView(
                message: emptyPoolMessage,
                hint: "非交易日、历史空池或早盘时段公开源可能无数据；退市整理证券若缺字段会被跳过"
            )
            .accessibilityIdentifier("pool.empty")
        } else {
            poolList
        }
    }

    private var poolList: some View {
        List {
            ToolkitProvenanceRow(
                observation: items.first?.observation,
                identifier: "pool.provenance"
            )
            .listRowInsets(EdgeInsets())
            .listRowBackground(DesignTokens.bg)
            .listRowSeparator(.hidden)

            ForEach(items) { item in
                poolRow(item)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(DesignTokens.bg)
                    .listRowSeparator(.hidden)
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .accessibilityIdentifier("pool.list")
    }

    private func poolRow(_ item: LimitUpItem) -> some View {
        let direction = kind == .limitDown ? -1.0 : 1.0
        let streakColor = UpDownColor.for_(direction)
        return QuoteNavigationLink(security: item.security, name: item.name) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(item.name)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                        .lineLimit(1)
                    Text(verbatim: item.security.code)
                        .font(DesignTypography.number(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                    if let streak = item.streak, streak > 0 {
                        Text(verbatim: "\(streak)\(kind == .limitDown ? String(localized: "连跌") : String(localized: "连板"))")
                            .font(DesignTypography.number(size: 9, weight: .bold))
                            .foregroundStyle(streakColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(streakColor.opacity(0.10))
                            .clipShape(Capsule())
                            .overlay { Capsule().stroke(streakColor, lineWidth: 1) }
                    }
                    Spacer(minLength: 5)
                    if let price = item.lastPrice, price != 0 {
                        Text(Format.price(price, market: item.security.market))
                            .font(DesignTypography.number(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.fg)
                    }
                    if let change = item.changePercent {
                        Text(Format.percent(change))
                            .font(DesignTypography.number(size: 11, weight: .bold))
                            .foregroundStyle(UpDownColor.for_(change))
                    }
                }

                if hasPoolSecondaryFields(item) {
                    HStack(spacing: 10) {
                        if let industry = nonEmpty(item.industry) {
                            ToolkitField(label: "行业", value: industry)
                        }
                        if let sealTime = nonEmpty(item.firstSealTime) {
                            ToolkitField(label: "封板时间", value: sealTime)
                        }
                        if let amount = item.sealAmount {
                            ToolkitField(label: "封单金额", value: Format.bigNumber(amount))
                        }
                        if let breaks = item.breakCount, breaks > 0 {
                            ToolkitField(
                                label: kind == .limitDown ? "开板次数" : "炸板次数",
                                value: "\(breaks)",
                                color: DesignTokens.amber
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(alignment: .leading) { movementBand(item.changePercent) }
            .overlay(alignment: .bottom) { AppHairlineDivider() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(item.name), \(item.security.code)"))
        .accessibilityValue(Text(poolAccessibilityValue(item)))
        .accessibilityIdentifier("pool.row.\(item.security.id)")
    }

    private func hasPoolSecondaryFields(_ item: LimitUpItem) -> Bool {
        nonEmpty(item.industry) != nil
            || nonEmpty(item.firstSealTime) != nil
            || item.sealAmount != nil
            || (item.breakCount ?? 0) > 0
    }

    @ViewBuilder
    private func movementBand(_ changePercent: Double?) -> some View {
        if let changePercent, changePercent != 0 {
            GeometryReader { proxy in
                LinearGradient(
                    colors: [
                        UpDownColor.for_(changePercent).opacity(0.22),
                        UpDownColor.for_(changePercent).opacity(0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: max(3, proxy.size.width * min(abs(changePercent) / 10, 1) * 0.34))
            }
            .accessibilityHidden(true)
        }
    }

    private func poolAccessibilityValue(_ item: LimitUpItem) -> String {
        var values: [String] = []
        if let price = item.lastPrice, price != 0 { values.append(Format.price(price, market: item.security.market)) }
        if let change = item.changePercent { values.append(Format.percent(change)) }
        if let streak = item.streak, streak > 0 {
            values.append("\(streak)\(kind == .limitDown ? String(localized: "连跌") : String(localized: "连板"))")
        }
        if let industry = nonEmpty(item.industry) { values.append("\(String(localized: "行业")) \(industry)") }
        if let sealTime = nonEmpty(item.firstSealTime) { values.append("\(String(localized: "封板时间")) \(sealTime)") }
        if let amount = item.sealAmount { values.append("\(String(localized: "封单金额")) \(Format.bigNumber(amount))") }
        return values.joined(separator: ", ")
    }

    private var emptyPoolMessage: LocalizedStringKey {
        switch kind {
        case .limitUp: return "今日暂无涨停池数据"
        case .broken: return "今日暂无炸板池数据"
        case .limitDown: return "今日暂无跌停池数据"
        case .strong: return "今日暂无强势股数据"
        }
    }

    private func poolIdentifier(_ value: StockPoolKind) -> String {
        switch value {
        case .limitUp: return "limitUp"
        case .broken: return "broken"
        case .limitDown: return "limitDown"
        case .strong: return "strong"
        }
    }

    private func load() async {
        let target = kind
        let hadExisting = !items.isEmpty
        let result: Result<[LimitUpItem], Error>
        do {
            result = .success(try await settings.repository.stockPool(kind: target))
        } catch {
            result = .failure(error)
        }
        guard !Task.isCancelled, kind == target else { return }
        switch result {
        case .success(let fetched):
            items = fetched
            loadError = nil
            loadState = fetched.isEmpty
                ? .cached
                : LoadPresentationState.resolve(
                    hasValue: true,
                    isLoading: false,
                    observation: fetched.first?.observation,
                    error: nil
                )
        case .failure(let error):
            if !hadExisting { items = [] }
            loadError = error
            loadState = LoadPresentationState.resolve(
                hasValue: hadExisting,
                isLoading: false,
                observation: items.first?.observation,
                error: error
            )
        }
    }
}
