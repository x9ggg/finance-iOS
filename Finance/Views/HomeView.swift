import SwiftUI

/// Home-only deferred breadth presentation. Generation checks prevent a cancelled
/// source from writing into a newer request, and cancellation returns to idle.
@MainActor
private final class HomeBreadthLoader: ObservableObject {
    @Published private(set) var state: DiscoverySectionState<MarketBreadth> = .idle
    private var generation = 0

    func load(repository: MarketDataProvider) async {
        generation += 1
        let requestGeneration = generation
        state = .loading
        do {
            let breadth = try await repository.marketBreadth()
            guard requestGeneration == generation else { return }
            guard !Task.isCancelled else {
                state = .idle
                return
            }
            state = .ready(breadth)
        } catch {
            guard requestGeneration == generation else { return }
            state = Task.isCancelled ? .idle : .failed(error)
        }
    }
}

/// Dense Home presentation: fixed A-share benchmarks, lazy breadth, tools,
/// watchlist preview and newswire. All values cross the Repository boundary.
struct HomeView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var watchlist: WatchlistStore
    @Environment(\.appSectionSelection) private var sectionSelection
    @StateObject private var loader = HomeDiscoveryLoader()
    @StateObject private var breadthLoader = HomeBreadthLoader()
    @State private var showsAgent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    heroSection
                    AppHairlineDivider()
                    breadthSection
                    AppHairlineDivider()
                    secondaryIndicesSection
                    AppHairlineDivider()
                    launcherSection
                    AppHairlineDivider()
                    watchlistPreviewSection
                    AppHairlineDivider()
                    newsSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .background(DesignTokens.bg)
            .refreshable { await reload() }
            .task(id: "\(settings.dataSourceRaw)-\(watchlist.entries.map(\.security.id).joined(separator: ","))") {
                await reload()
            }
            .appRootChrome(section: .home) {
                AgentEntryButton(identifier: "header.action.agent.home") {
                    showsAgent = true
                }
            }
            .navigationDestination(isPresented: $showsAgent) {
                AgentCodeInputView()
            }
        }
    }

    @ViewBuilder
    private var heroSection: some View {
        if let quote = quote(for: MarketIndexCatalog.aShare[0]) {
            QuoteNavigationLink(security: quote.security, name: canonicalIndexName(for: quote.security)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("上证指数")
                                .font(DesignTypography.text(size: 13, weight: .semibold))
                                .foregroundStyle(DesignTokens.fg)
                            Text(quote.security.code)
                                .font(DesignTypography.number(size: 10, weight: .medium))
                                .foregroundStyle(DesignTokens.fg3)
                        }
                        Spacer()
                        observationTime(quote.timestamp)
                    }

                    if let price = quote.lastPrice {
                        Text(Format.price(price, market: quote.security.market))
                            .font(DesignTypography.number(size: 38, weight: .bold))
                            .foregroundStyle(UpDownColor.for_(quote.changePercent))
                    }

                    if quote.change != nil || quote.changePercent != nil {
                        HStack(spacing: 10) {
                            Text(Format.change(quote.change, market: quote.security.market))
                            Text(Format.percent(quote.changePercent))
                        }
                        .font(DesignTypography.number(size: 14, weight: .semibold))
                        .foregroundStyle(UpDownColor.for_(quote.changePercent))
                    }

                    MarketSparklineView(
                        security: quote.security,
                        height: 84,
                        showsZeroAxis: true
                    )

                }
                .padding(.vertical, 14)
                .accessibilityElement(children: .contain)
            }
            .accessibilityIdentifier("home.hero.\(quote.security.id)")
        } else if loader.indices.value != nil {
            DataUnavailableView(message: "暂无数据")
                .accessibilityIdentifier("load.state.home.indices.empty")
        } else if let error = loader.indices.error {
            LoadingErrorView(error: error) { Task { await reload() } }
                .accessibilityIdentifier("load.state.home.indices.failed")
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 210)
                .accessibilityIdentifier("load.state.home.indices.loading")
        }
    }

    private var secondaryIndicesSection: some View {
        HStack(spacing: 10) {
            ForEach(Array(MarketIndexCatalog.aShare.dropFirst())) { security in
                if let quote = quote(for: security) {
                    QuoteNavigationLink(security: security, name: canonicalIndexName(for: security)) {
                        secondaryIndexCard(security: security, quote: quote)
                    }
                    .accessibilityIdentifier("home.secondary.\(security.id)")
                } else {
                    secondaryIndexCard(security: security, quote: nil)
                        .accessibilityIdentifier("home.secondary.\(security.id)")
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func secondaryIndexCard(security: SecurityID, quote: Quote?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(LocalizedStringKey(canonicalIndexName(for: security)))
                .font(DesignTypography.text(size: 11, weight: .semibold))
                .foregroundStyle(DesignTokens.fg2)
            if let quote {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let price = quote.lastPrice {
                        Text(Format.price(price, market: security.market))
                            .font(DesignTypography.number(size: 16, weight: .semibold))
                    }
                    if quote.changePercent != nil {
                        Text(Format.percent(quote.changePercent))
                            .font(DesignTypography.number(size: 10, weight: .semibold))
                    }
                }
                .foregroundStyle(UpDownColor.for_(quote.changePercent))
                MarketSparklineView(security: security, height: 34)
            } else {
                Group {
                    if loader.indices.value != nil {
                        Text("暂无数据")
                            .accessibilityIdentifier("load.state.home.secondary.\(security.id).empty")
                    } else if loader.indices.error != nil {
                        Text("加载失败")
                            .accessibilityIdentifier("load.state.home.secondary.\(security.id).failed")
                    } else {
                        ProgressView()
                            .accessibilityIdentifier("load.state.home.secondary.\(security.id).loading")
                    }
                }
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
                .frame(maxWidth: .infinity, minHeight: 55, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(DesignTokens.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
    }

    private var breadthSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("市场概览")
                .accessibilityIdentifier("home.breadth.title")
            breadthContent
        }
        .padding(.vertical, 13)
        .task(id: settings.dataSourceRaw) {
            await breadthLoader.load(repository: settings.repository)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.breadth.state")
        .accessibilityValue(Text(breadthAccessibilityValue))
    }

    @ViewBuilder
    private var breadthContent: some View {
        if let breadth = breadthLoader.state.value {
            HStack(spacing: 0) {
                if let amount = primaryIndexQuote?.amount {
                    breadthTextMetric("成交额", value: Format.bigNumber(amount), color: DesignTokens.fg2)
                }
                breadthMetric("上涨", value: breadth.riseCount, color: UpDownColor.up)
                breadthMetric("下跌", value: breadth.fallCount, color: UpDownColor.down)
                breadthMetric("平盘", value: breadth.flatCount, color: DesignTokens.flat)
                breadthMetric("涨停", value: breadth.limitUpCount, color: UpDownColor.up)
            }
            if breadth.riseCount + breadth.fallCount + breadth.flatCount > 0 {
                breadthRatioBar(breadth)
            }
        } else if let error = breadthLoader.state.error {
            if let amount = primaryIndexQuote?.amount {
                breadthTextMetric("成交额", value: Format.bigNumber(amount), color: DesignTokens.fg2)
            }
            LoadingErrorView(error: error) {
                Task {
                    await breadthLoader.load(repository: settings.repository)
                }
            }
        } else {
            HStack(spacing: 0) {
                if let amount = primaryIndexQuote?.amount {
                    breadthTextMetric("成交额", value: Format.bigNumber(amount), color: DesignTokens.fg2)
                }
                ForEach(["上涨", "下跌", "平盘", "涨停"], id: \.self) { title in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(LocalizedStringKey(title))
                            .font(DesignTypography.text(size: 9, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(DesignTokens.raised)
                            .frame(width: 34, height: 12)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func breadthMetric(_ title: LocalizedStringKey, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(DesignTypography.text(size: 9, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
            Text(value, format: .number)
                .font(DesignTypography.number(size: 13, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breadthTextMetric(_ title: LocalizedStringKey, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(DesignTypography.text(size: 9, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
            Text(value)
                .font(DesignTypography.number(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breadthRatioBar(_ breadth: MarketBreadth) -> some View {
        let rise = Double(breadth.riseCount)
        let fall = Double(breadth.fallCount)
        let flat = Double(breadth.flatCount)
        let total = max(rise + fall + flat, 1)
        return GeometryReader { proxy in
            HStack(spacing: 1) {
                Rectangle().fill(UpDownColor.up).frame(width: proxy.size.width * rise / total)
                Rectangle().fill(DesignTokens.flat).frame(width: proxy.size.width * flat / total)
                Rectangle().fill(UpDownColor.down).frame(width: proxy.size.width * fall / total)
            }
            .clipShape(Capsule())
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }

    private struct LauncherItem: Identifiable {
        let title: String
        let icon: String
        let destination: AnyView
        var id: String { title }
    }

    private var launcherItems: [LauncherItem] {
        [
            .init(title: "打板雷达", icon: "bolt.fill", destination: AnyView(LazyView(LimitUpView()))),
            .init(title: "龙虎榜", icon: "list.star", destination: AnyView(LazyView(DragonTigerView()))),
            .init(title: "资金流", icon: "arrow.left.arrow.right", destination: AnyView(LazyView(FundFlowRankView()))),
            .init(title: "涨跌统计", icon: "chart.bar.fill", destination: AnyView(LazyView(MarketStatsView()))),
            .init(title: "板块排行", icon: "square.grid.2x2.fill", destination: AnyView(LazyView(BoardListView()))),
            .init(title: "新股日历", icon: "calendar", destination: AnyView(LazyView(IPOCalendarView()))),
            .init(title: "可转债", icon: "arrow.triangle.2.circlepath", destination: AnyView(LazyView(ConvertibleBondView()))),
        ]
    }

    private var launcherSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            AppSectionCaption("快捷工具")
                .accessibilityIdentifier("home.launcher.title")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(launcherItems) { item in
                        NavigationLink(destination: item.destination) {
                            VStack(spacing: 6) {
                                Image(systemName: item.icon)
                                    .font(DesignTypography.text(size: 16, weight: .semibold))
                                    .foregroundStyle(DesignTokens.acc)
                                Text(LocalizedStringKey(item.title))
                                    .font(DesignTypography.text(size: 10, weight: .medium))
                                    .foregroundStyle(DesignTokens.fg2)
                                    .lineLimit(1)
                            }
                            .frame(width: 62, height: 58)
                            .background(DesignTokens.raised)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home.launcher.\(item.title)")
                    }
                }
            }
            .accessibilityIdentifier("home.launcher.scroll")
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.launcher")
    }

    private var watchlistPreviewSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                AppSectionCaption("自选")
                Spacer()
                Button {
                    sectionSelection.wrappedValue = .watchlist
                } label: {
                    Text("查看全部 \(watchlist.entries.count) 只 ›")
                        .font(DesignTypography.text(size: 11, weight: .semibold))
                        .foregroundStyle(DesignTokens.acc)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.watchlist.more")
            }

            if watchlist.entries.isEmpty {
                Text("添加自选后将在此显示摘要")
                    .font(DesignTypography.text(size: 11))
                    .foregroundStyle(DesignTokens.fg3)
            } else if let quotes = loader.watchlistSummary.value {
                if quotes.isEmpty {
                    DataUnavailableView(message: "暂无数据")
                        .accessibilityIdentifier("load.state.home.watchlist.empty")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(quotes.prefix(4))) { quote in
                            let displayName = watchlistDisplayName(for: quote)
                            QuoteNavigationLink(security: quote.security, name: displayName) {
                                HStack(spacing: 9) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(displayName)
                                            .font(DesignTypography.text(size: 12, weight: .semibold))
                                            .foregroundStyle(DesignTokens.fg)
                                            .lineLimit(1)
                                        Text(quote.security.code)
                                            .font(DesignTypography.number(size: 9, weight: .medium))
                                            .foregroundStyle(DesignTokens.fg3)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    MarketSparklineView(
                                        security: quote.security,
                                        height: 28,
                                        identifierPrefix: "home.watchlist.sparkline"
                                    )
                                    .frame(width: 72)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        if let price = quote.lastPrice {
                                            Text(Format.price(price, market: quote.security.market))
                                        }
                                        if quote.changePercent != nil {
                                            Text(Format.percent(quote.changePercent))
                                        }
                                    }
                                    .font(DesignTypography.number(size: 11, weight: .semibold))
                                    .foregroundStyle(UpDownColor.for_(quote.changePercent))
                                    .frame(width: 76, alignment: .trailing)
                                }
                                .padding(.vertical, 8)
                                .overlay(alignment: .bottom) { AppHairlineDivider() }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text("\(displayName), \(quote.security.code)"))
                            .accessibilityValue(Text("\(Format.price(quote.lastPrice, market: quote.security.market)), \(Format.percent(quote.changePercent))"))
                            .accessibilityIdentifier("home.watchlist.row.\(quote.security.id)")
                        }
                    }
                }
            } else if let error = loader.watchlistSummary.error {
                LoadingErrorView(error: error) { Task { await reload() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 54)
            }
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.watchlist.preview")
    }

    private var newsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                AppSectionCaption("要闻")
                    .accessibilityIdentifier("home.news")
                Spacer()
                NavigationLink {
                    LazyView(NewsView())
                } label: {
                    Text("7×24 ›")
                        .font(DesignTypography.text(size: 11, weight: .semibold))
                        .foregroundStyle(DesignTokens.acc)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.news.more")
            }

            if let items = loader.headlines.value {
                if items.isEmpty {
                    DataUnavailableView(message: "暂无数据")
                        .accessibilityIdentifier("load.state.home.news.empty")
                } else {
                    ForEach(Array(items.prefix(6))) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if let publishedAt = item.publishedAt {
                                Text(Format.shortTime(publishedAt))
                                    .font(DesignTypography.number(size: 9, weight: .medium))
                                    .foregroundStyle(DesignTokens.fg3)
                                    .frame(width: 48, alignment: .leading)
                            }
                            Text(item.title)
                                .font(DesignTypography.text(size: 12, weight: .medium))
                                .foregroundStyle(DesignTokens.fg)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 7)
                        .overlay(alignment: .bottom) { AppHairlineDivider() }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else if let error = loader.headlines.error {
                LoadingErrorView(error: error) { Task { await reload() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 70)
            }
        }
        .padding(.vertical, 13)
    }

    private func quote(for security: SecurityID) -> Quote? {
        loader.indices.value?.first { $0.security == security }
    }

    private var primaryIndexQuote: Quote? {
        quote(for: MarketIndexCatalog.aShare[0])
    }

    private func canonicalIndexName(for security: SecurityID) -> String {
        switch security.id {
        case "sh.000001": return "上证指数"
        case "sz.399001": return "深证成指"
        case "sz.399006": return "创业板指"
        default: return security.code
        }
    }

    private func watchlistDisplayName(for quote: Quote) -> String {
        guard quote.name == quote.security.code,
              let storedName = watchlist.entries.first(where: { $0.security == quote.security })?.name else {
            return quote.name
        }
        return storedName
    }

    @ViewBuilder
    private func observationTime(_ date: Date?) -> some View {
        if let date {
            Text(date, format: .dateTime.hour().minute().second())
                .font(DesignTypography.number(size: 9, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
        } else {
            Text("观测时间未知")
                .font(DesignTypography.text(size: 9, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
        }
    }

    private var breadthAccessibilityValue: String {
        if let breadth = breadthLoader.state.value {
            return "\(breadth.riseCount), \(breadth.fallCount), \(breadth.flatCount), \(breadth.limitUpCount)"
        }
        if breadthLoader.state.isLoading { return String(localized: "加载中") }
        if breadthLoader.state.error != nil { return String(localized: "加载失败") }
        return ""
    }

    private func reload() async {
        await loader.reload(
            provider: settings.repository,
            indexSecurities: MarketIndexCatalog.aShare,
            watchlistSecurities: watchlist.entries.map(\.security)
        )
    }
}
