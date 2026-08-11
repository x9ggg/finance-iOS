import SwiftUI

// MARK: - 涨跌统计（涨跌家数、涨跌停与分布）

struct MarketStatsView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var breadth: MarketBreadth?
    @State private var breadthError: Error?
    @State private var breadthState: LoadPresentationState = .loading

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let breadth = breadth, breadthTotal(breadth) > 0 {
                    countsCard(breadth)
                    histogramCard(breadth)
                    if let note = breadth.methodologyNote {
                        Text(note)
                            .font(DesignTypography.text(size: 10, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("breadth.methodology")
                    }
                    if let provenance = Format.provenance(breadth.observation) {
                        Text(verbatim: provenance)
                            .font(DesignTypography.number(size: 10, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                } else if breadth != nil {
                    DataUnavailableView(message: "暂无涨跌统计数据")
                        .accessibilityIdentifier("market-stats.empty")
                } else if let error = breadthError {
                    LoadingErrorView(error: error) { Task { await load() } }
                        .accessibilityIdentifier("load.state.\(breadthState.rawValue)")
                } else {
                    VStack(spacing: 10) {
                        ProgressView().tint(DesignTokens.acc)
                        Text("正在统计全市场约 5500 只个股…")
                            .font(DesignTypography.text(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.fg2)
                    }
                    .padding(.vertical, 40)
                    .accessibilityLabel(Text("加载中"))
                    .accessibilityIdentifier("load.state.\(breadthState.rawValue)")
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .refreshable { await load() }
        .task(id: settings.dataSourceRaw) { await load() }
        .appDetailChrome(
            title: Text("涨跌统计"),
            subtitle: Text("市场"),
            identifier: "market-stats"
        ) {
            Button {
                Task { await load() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("刷新"))
            .accessibilityIdentifier("detail.refresh")
        }
    }

    private func countsCard(_ breadth: MarketBreadth) -> some View {
        VStack(spacing: 10) {
            AppSectionCaption("市场概览")
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                countCell("上涨", breadth.riseCount, UpDownColor.up)
                countCell("平盘", breadth.flatCount, DesignTokens.flat)
                countCell("下跌", breadth.fallCount, UpDownColor.down)
            }
            // 涨跌比例条
            GeometryReader { geo in
                let total = max(breadth.riseCount + breadth.fallCount + breadth.flatCount, 1)
                HStack(spacing: 2) {
                    Rectangle()
                        .fill(UpDownColor.up)
                        .frame(width: geo.size.width * CGFloat(breadth.riseCount) / CGFloat(total))
                    Rectangle()
                        .fill(DesignTokens.flat.opacity(0.45))
                        .frame(width: geo.size.width * CGFloat(breadth.flatCount) / CGFloat(total))
                    Rectangle()
                        .fill(UpDownColor.down)
                }
                .cornerRadius(2)
            }
            .frame(height: 6)
            HStack {
                Text("涨停 \(breadth.limitUpCount)")
                    .foregroundColor(UpDownColor.up)
                Spacer()
                Text("跌停 \(breadth.limitDownCount)")
                    .foregroundColor(UpDownColor.down)
            }
            .font(.system(.footnote, design: .monospaced).weight(.medium))
        }
        .padding(14)
        .background(DesignTokens.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(DesignTokens.line2, lineWidth: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("市场概览"))
        .accessibilityValue(Text(marketStatsAccessibilityValue(breadth)))
        .accessibilityIdentifier("market-stats.counts")
    }

    private func countCell(_ title: LocalizedStringKey, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text("\(count)")
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundColor(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(DesignTokens.fg3)
        }
        .frame(maxWidth: .infinity)
    }

    /// 涨跌分布直方图：按涨跌幅分成 9 档统计家数
    private func histogramCard(_ breadth: MarketBreadth) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("涨跌分布")
            GeometryReader { geo in
                let maxCount = max(breadth.buckets.max() ?? 1, 1)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(breadth.buckets.indices, id: \.self) { index in
                        VStack(spacing: 2) {
                            Text("\(breadth.buckets[index])")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(DesignTokens.fg3)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(index < 4 ? UpDownColor.down : (index == 4 ? DesignTokens.flat : UpDownColor.up))
                                .frame(height: max(CGFloat(breadth.buckets[index]) / CGFloat(maxCount) * (geo.size.height - 30), 2))
                            Text(MarketBreadth.bucketLabels[index])
                                .font(.system(size: 7))
                                .foregroundStyle(DesignTokens.fg3)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(height: 150)
        }
        .padding(14)
        .background(DesignTokens.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(DesignTokens.line2, lineWidth: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("涨跌分布"))
        .accessibilityValue(Text(histogramAccessibilityValue(breadth)))
        .accessibilityIdentifier("market-stats.histogram")
    }

    private func load() async {
        let repository = settings.repository
        do {
            breadth = try await repository.marketBreadth()
            breadthError = nil
            breadthState = LoadPresentationState.resolve(
                hasValue: breadth != nil,
                isLoading: false,
                observation: breadth?.observation,
                error: nil
            )
        } catch {
            guard !Task.isCancelled else { return }
            breadthError = error
            breadthState = LoadPresentationState.resolve(
                hasValue: breadth != nil,
                isLoading: false,
                observation: breadth?.observation,
                error: error
            )
        }
    }

    private func marketStatsAccessibilityValue(_ breadth: MarketBreadth) -> String {
        "\(String(localized: "上涨")) \(breadth.riseCount), \(String(localized: "平盘")) \(breadth.flatCount), \(String(localized: "下跌")) \(breadth.fallCount), \(String(localized: "涨停")) \(breadth.limitUpCount), \(String(localized: "跌停")) \(breadth.limitDownCount)"
    }

    private func breadthTotal(_ breadth: MarketBreadth) -> Int {
        breadth.riseCount + breadth.flatCount + breadth.fallCount
    }

    private func histogramAccessibilityValue(_ breadth: MarketBreadth) -> String {
        zip(MarketBreadth.bucketLabels, breadth.buckets)
            .map { "\($0) \($1)" }
            .joined(separator: ", ")
    }

}

// MARK: - 龙虎榜（公开列表级字段与上榜原因）

private struct DragonTigerField: View {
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

struct DragonTigerView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var items: [DragonTigerItem] = []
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
                    message: "暂无龙虎榜数据",
                    hint: "仅列表级公开字段：日期、上榜原因、净买额等。营业部买卖明细无可靠公开源，未展示。"
                )
                .accessibilityIdentifier("dragon-tiger.empty")
            } else {
                dragonList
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
            title: Text("龙虎榜"),
            subtitle: Text("市场"),
            identifier: "dragon-tiger"
        )
    }

    private var dragonList: some View {
        List {
            // The API exposes list-level fields only. Keep the limitation visible
            // instead of implying that broker-seat details were fetched.
            Text("仅列表级公开字段：日期、上榜原因、净买额等。营业部买卖明细无可靠公开源，未展示。")
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .listRowInsets(EdgeInsets())
                .listRowBackground(DesignTokens.bg)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("dragon-tiger.provenance")

            ForEach(items) { item in
                dragonRow(item)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(DesignTokens.bg)
                    .listRowSeparator(.hidden)
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .accessibilityIdentifier("dragon-tiger.list")
    }

    private func dragonRow(_ item: DragonTigerItem) -> some View {
        QuoteNavigationLink(security: item.security, name: item.name) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(item.name)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                        .lineLimit(1)
                    Text(verbatim: item.security.code)
                        .font(DesignTypography.number(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                    Spacer(minLength: 7)
                    if let change = item.changePercent {
                        Text(Format.percent(change))
                            .font(DesignTypography.number(size: 11, weight: .bold))
                            .foregroundStyle(UpDownColor.for_(change))
                    }
                }

                if let reason = nonEmptyDragon(item.reason) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("上榜原因")
                            .font(DesignTypography.text(size: 9, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                        Text(verbatim: reason)
                            .font(DesignTypography.text(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.fg2)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if hasDragonDetails(item) {
                    HStack(spacing: 10) {
                        if let date = nonEmptyDragon(item.tradeDate) {
                            DragonTigerField(label: "日期", value: date)
                        }
                        if let netBuy = item.netBuyAmount {
                            DragonTigerField(
                                label: "净买额",
                                value: Format.bigNumber(netBuy),
                                color: UpDownColor.for_(netBuy)
                            )
                        }
                        if let turnover = item.turnoverRate {
                            DragonTigerField(label: "换手率", value: Format.rate(turnover))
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
        .accessibilityValue(Text(dragonAccessibilityValue(item)))
        .accessibilityIdentifier("dragon-tiger.row.\(item.security.id)")
    }

    private func hasDragonDetails(_ item: DragonTigerItem) -> Bool {
        nonEmptyDragon(item.tradeDate) != nil || item.netBuyAmount != nil || item.turnoverRate != nil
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

    private func dragonAccessibilityValue(_ item: DragonTigerItem) -> String {
        var values: [String] = []
        if let change = item.changePercent { values.append(Format.percent(change)) }
        if let reason = nonEmptyDragon(item.reason) { values.append(reason) }
        if let date = nonEmptyDragon(item.tradeDate) { values.append("\(String(localized: "日期")) \(date)") }
        if let netBuy = item.netBuyAmount { values.append("\(String(localized: "净买额")) \(Format.bigNumber(netBuy))") }
        if let turnover = item.turnoverRate { values.append("\(String(localized: "换手率")) \(Format.rate(turnover))") }
        return values.joined(separator: ", ")
    }

    private func load() async {
        let hadExisting = !items.isEmpty
        let result: Result<[DragonTigerItem], Error>
        do {
            result = .success(try await settings.repository.dragonTiger(count: 50))
        } catch {
            result = .failure(error)
        }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let fetched):
            items = fetched
            loadError = nil
            // DragonTigerItem currently has no SourceObservation field; a
            // successful value therefore carries the repository's cached/local
            // presentation state without inventing a source or timestamp.
            loadState = .cached
        case .failure(let error):
            if !hadExisting { items = [] }
            loadError = error
            loadState = LoadPresentationState.resolve(
                hasValue: hadExisting,
                isLoading: false,
                observation: nil,
                error: error
            )
        }
    }
}

private func nonEmptyDragon(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return value
}

// MARK: - 资金流排行（按主力净额与占比排序）

struct FundFlowRankView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var items: [FundFlowRankItem] = []
    @State private var loadError: Error?
    @State private var loadState: LoadPresentationState = .loading
    @State private var sort: FundFlowRankSort = .mainNetDesc
    @State private var requestGeneration = 0

    var body: some View {
        VStack(spacing: 0) {
            sortChips
            Group {
                if let error = loadError, items.isEmpty {
                    ScrollView {
                        LoadingErrorView(error: error) { Task { await reload() } }
                            .accessibilityIdentifier("load.state.\(loadState.rawValue)")
                    }
                } else if loadState == .loading, items.isEmpty {
                    ProgressView()
                        .tint(DesignTokens.acc)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(Text("加载中"))
                        .accessibilityIdentifier("load.state.loading")
                } else if items.isEmpty {
                    DataUnavailableView(message: "暂无资金流排行数据")
                        .accessibilityIdentifier("fund-flow.empty")
                } else {
                    fundFlowList
                }
            }
        }
        .background(DesignTokens.bg)
        .accessibilityIdentifier("market.fundFlowRank")
        .refreshable { await reload() }
        .task(id: settings.dataSourceRaw) { await reload() }
        .appDetailChrome(
            title: Text("主力净流入排行"),
            subtitle: Text("市场"),
            identifier: "fund-flow"
        )
    }

    private var sortChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FundFlowRankSort.allCases) { option in
                    Button {
                        guard sort != option else { return }
                        // The source request is not sort-specific. Clear rendered rows before
                        // reloading and invalidate an older response before switching order.
                        let generation = beginLoad()
                        sort = option
                        Task { await load(generation: generation) }
                    } label: {
                        Text(sortTitle(option))
                            .font(DesignTypography.text(size: 11, weight: .semibold))
                            .foregroundStyle(sort == option ? DesignTokens.accInk : DesignTokens.fg2)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 32)
                            .background(sort == option ? DesignTokens.acc : DesignTokens.raised)
                            .clipShape(Capsule())
                            .overlay {
                                Capsule().stroke(sort == option ? DesignTokens.acc : DesignTokens.line2, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(sortTitle(option)))
                    .accessibilityValue(Text(sort == option ? "已选中" : "未选中"))
                    .accessibilityIdentifier("fund-flow.sort.\(sortIdentifier(option))")
                    .accessibilityAddTraits(sort == option ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .accessibilityIdentifier("fund-flow.sort")
    }

    private var fundFlowList: some View {
        List(sort.sorted(items)) { item in
            QuoteNavigationLink(security: item.security, name: item.name) {
                fundFlowRow(item)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(DesignTokens.bg)
            .listRowSeparator(.hidden)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(item.name), \(item.security.code)"))
            .accessibilityValue(Text(fundFlowAccessibilityValue(item)))
            .accessibilityIdentifier("fund-flow.row.\(item.security.id)")
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .accessibilityIdentifier("fund-flow.list")
    }

    private func fundFlowRow(_ item: FundFlowRankItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                Text(verbatim: item.security.code)
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if let price = item.lastPrice {
                    Text(Format.price(price, market: item.security.market))
                        .font(DesignTypography.number(size: 12, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                }
                if let changePercent = item.changePercent {
                    Text(Format.percent(changePercent))
                        .font(DesignTypography.number(size: 10, weight: .bold))
                        .foregroundStyle(UpDownColor.for_(changePercent))
                }
            }
            .frame(minWidth: 56, alignment: .trailing)
            VStack(alignment: .trailing, spacing: 4) {
                if let mainNet = item.mainNet {
                    Text(Format.bigNumber(mainNet))
                        .font(DesignTypography.number(size: 12, weight: .bold))
                        .foregroundStyle(UpDownColor.for_(mainNet))
                }
                if let mainNetRatio = item.mainNetRatio {
                    Text(verbatim: "\(String(localized: "占比")) \(Format.rate(mainNetRatio))")
                        .font(DesignTypography.text(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
            }
            .frame(minWidth: 86, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { AppHairlineDivider() }
    }

    private func fundFlowAccessibilityValue(_ item: FundFlowRankItem) -> String {
        [
            item.lastPrice.map { "\(String(localized: "价格")) \(Format.price($0, market: item.security.market))" },
            item.changePercent.map { Format.percent($0) },
            item.mainNet.map { "\(String(localized: "主力净额")) \(Format.bigNumber($0))" },
            item.mainNetRatio.map { "\(String(localized: "占比")) \(Format.rate($0))" },
        ].compactMap { $0 }.joined(separator: ", ")
    }

    private func sortTitle(_ sort: FundFlowRankSort) -> LocalizedStringKey {
        switch sort {
        case .mainNetDesc: return "主力净流入"
        case .mainRatioDesc: return "主力净占比"
        case .changePercentDesc: return "涨跌幅"
        }
    }

    private func sortIdentifier(_ sort: FundFlowRankSort) -> String {
        switch sort {
        case .mainNetDesc: return "mainNetDesc"
        case .mainRatioDesc: return "mainRatioDesc"
        case .changePercentDesc: return "changePercentDesc"
        }
    }

    private func reload() async {
        let generation = beginLoad()
        await load(generation: generation)
    }

    private func load(generation: Int) async {
        do {
            let fetched = try await settings.repository.fundFlowRanking(count: 50)
            guard !Task.isCancelled, generation == requestGeneration else { return }
            items = fetched
            loadError = nil
            loadState = .cached
        } catch {
            guard !Task.isCancelled, generation == requestGeneration else { return }
            loadError = error
            loadState = LoadPresentationState.resolve(
                hasValue: !items.isEmpty,
                isLoading: false,
                observation: nil,
                error: error
            )
        }
    }

    private func beginLoad() -> Int {
        requestGeneration += 1
        items = []
        loadError = nil
        loadState = .loading
        return requestGeneration
    }
}

// MARK: - 可转债（价格、正股、转股与溢价）

struct ConvertibleBondView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var bonds: [ConvertibleBond] = []
    @State private var loadError: Error?
    @State private var loadState: LoadPresentationState = .loading

    var body: some View {
        Group {
            if let error = loadError, bonds.isEmpty {
                ScrollView { LoadingErrorView(error: error) { Task { await load() } } }
                    .accessibilityIdentifier("load.state.\(loadState.rawValue)")
            } else if loadState == .loading, bonds.isEmpty {
                ProgressView()
                    .tint(DesignTokens.acc)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(Text("加载中"))
                    .accessibilityIdentifier("load.state.loading")
            } else if bonds.isEmpty {
                DataUnavailableView(message: "暂无可转债数据")
                    .accessibilityIdentifier("convertible-bonds.empty")
            } else {
                List(bonds) { bond in
                    QuoteNavigationLink(security: bond.security, name: bond.name) {
                        convertibleBondRow(bond)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(DesignTokens.bg)
                    .listRowSeparator(.hidden)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(bond.name), \(bond.security.code)"))
                    .accessibilityValue(Text(convertibleAccessibilityValue(bond)))
                    .accessibilityIdentifier("convertible-bonds.row.\(bond.security.id)")
                }
                .environment(\.defaultMinListRowHeight, 0)
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(DesignTokens.bg)
                .accessibilityIdentifier("convertible-bonds.list")
            }
        }
        .background(DesignTokens.bg)
        .refreshable { await load() }
        .task(id: settings.dataSourceRaw) { await load() }
        .appDetailChrome(
            title: Text("可转债"),
            subtitle: Text("市场"),
            identifier: "convertible-bonds"
        )
    }

    private func convertibleBondRow(_ bond: ConvertibleBond) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bond.name)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                        .lineLimit(1)
                    Text(verbatim: bond.security.code)
                        .font(DesignTypography.number(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
                Spacer(minLength: 8)
                if let price = bond.lastPrice {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(Format.price(price, market: bond.security.market))
                            .font(DesignTypography.number(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.fg)
                        if let changePercent = bond.changePercent {
                            Text(Format.percent(changePercent))
                                .font(DesignTypography.number(size: 10, weight: .bold))
                                .foregroundStyle(UpDownColor.for_(changePercent))
                        }
                    }
                } else if bond.listingDate == nil {
                    AppCapsuleChip(title: "待上市", foreground: DesignTokens.amber, fill: DesignTokens.amber.opacity(0.12))
                }
            }
            convertibleDetails(bond)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { AppHairlineDivider() }
    }

    @ViewBuilder
    private func convertibleDetails(_ bond: ConvertibleBond) -> some View {
        let details = convertibleDetailValues(bond)
        if !details.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                ForEach(details) { detail in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(detail.title)
                            .font(DesignTypography.text(size: 9, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                        Text(detail.value)
                            .font(DesignTypography.number(size: 10, weight: .medium))
                            .foregroundStyle(detail.color)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func convertibleDetailValues(_ bond: ConvertibleBond) -> [ConvertibleBondDetail] {
        [
            bond.stockName.map { name in
                let price = bond.stockPrice.map { Format.price($0, market: .sh) }
                return ConvertibleBondDetail(id: "stock", title: "正股", accessibilityTitle: String(localized: "正股"), value: [name, price].compactMap { $0 }.joined(separator: " "), color: DesignTokens.fg2)
            },
            bond.convertPrice.map { ConvertibleBondDetail(id: "convert-price", title: "转股价", accessibilityTitle: String(localized: "转股价"), value: Format.price($0, market: .sh), color: DesignTokens.fg2) },
            bond.convertValue.map { ConvertibleBondDetail(id: "convert-value", title: "转股价值", accessibilityTitle: String(localized: "转股价值"), value: Format.price($0, market: .sh), color: DesignTokens.fg2) },
            bond.premiumRate.map { ConvertibleBondDetail(id: "premium", title: "溢价率", accessibilityTitle: String(localized: "溢价率"), value: Format.rate($0), color: UpDownColor.for_($0)) },
        ].compactMap { $0 }
    }

    private func convertibleAccessibilityValue(_ bond: ConvertibleBond) -> String {
        var values: [String] = []
        if let price = bond.lastPrice { values.append("\(String(localized: "价格")) \(Format.price(price, market: bond.security.market))") }
        if let changePercent = bond.changePercent { values.append(Format.percent(changePercent)) }
        if bond.lastPrice == nil, bond.listingDate == nil { values.append(String(localized: "待上市")) }
        values.append(contentsOf: convertibleDetailValues(bond).map { "\($0.accessibilityTitle) \($0.value)" })
        return values.joined(separator: ", ")
    }

    private func load() async {
        let hadBonds = !bonds.isEmpty
        do {
            bonds = try await settings.repository.convertibleBonds(count: 50)
            loadError = nil
            loadState = .cached
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error
            loadState = LoadPresentationState.resolve(
                hasValue: hadBonds,
                isLoading: false,
                observation: nil,
                error: error
            )
        }
    }
}

private struct ConvertibleBondDetail: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let accessibilityTitle: String
    let value: String
    let color: Color
}
