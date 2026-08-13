import SwiftUI

/// Dense stock-detail presentation backed exclusively by `AppSettings.repository`.
/// Missing optional values are omitted; this page never invents market content.
struct StockDetailView: View {
    let security: SecurityID
    let name: String

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var watchlist: WatchlistStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var quote: Quote?
    @State private var loadError: Error?
    @State private var isQuoteLoading = true
    @State private var showsPaperBuy = false
    @State private var showsAgentAnalysis = false

    enum ChartMode: Equatable {
        case minute(days: Int)
        case kline(KLinePeriod)

        var title: String {
            switch self {
            case .minute(let days): return days > 1 ? "五日" : "分时"
            case .kline(let period): return period.rawValue
            }
        }

        var identifier: String {
            switch self {
            case .minute(let days): return days > 1 ? "five-day" : "minute"
            case .kline(.day): return "day"
            case .kline(.week): return "week"
            case .kline(.month): return "month"
            case .kline: return "intraday"
            }
        }
    }

    @State private var chartMode: ChartMode = Self.initialMode
    @State private var minuteData: [Int: MinuteChart] = [:]
    @State private var klineData: [String: [KLineBar]] = [:]
    @State private var chartError: Error?

    private static var initialMode: ChartMode {
#if DEBUG
        guard let raw = ProcessInfo.processInfo.environment["UITEST_CHART"] else {
            return .minute(days: 1)
        }
        if raw == "分时" { return .minute(days: 1) }
        if raw == "五日" { return .minute(days: 5) }
        if let period = KLinePeriod(rawValue: raw) { return .kline(period) }
#endif
        return .minute(days: 1)
    }

    private var displayName: String { quote?.name ?? name }

    private var quotePresentation: LoadPresentationState {
        LoadPresentationState.resolve(
            hasValue: quote != nil,
            isLoading: isQuoteLoading,
            observation: quote?.observation,
            error: loadError
        )
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                offerHeader
                AppHairlineDivider()
                chartSection
                AppHairlineDivider()
                OrderBookTickSection(
                    security: security,
                    prevClose: quote?.prevClose
                )
                if !security.isIndex {
                    AppHairlineDivider()
                    FundFlowSection(security: security)
                }
                AppHairlineDivider()
                F10ProfileSection(security: security)
                AppHairlineDivider()
                StockNewsSection(security: security)
            }
            .padding(.bottom, 12)
        }
        .accessibilityIdentifier("detail.scroll")
        .background(DesignTokens.bg)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            detailActionBar
        }
        .task(id: "\(settings.dataSourceRaw)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            watchlist.recordViewed(security: security, name: displayName)
            await loadQuote()
        }
        .task(id: "\(settings.refreshInterval)-\(scenePhase)") {
            guard settings.refreshInterval > 0, scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(settings.refreshInterval))
                guard !Task.isCancelled, scenePhase == .active else { return }
                async let nextQuote: Void = loadQuote()
                async let nextChart: Void = loadChart()
                _ = await (nextQuote, nextChart)
            }
        }
        .refreshable {
            async let nextQuote: Void = loadQuote()
            async let nextChart: Void = loadChart()
            _ = await (nextQuote, nextChart)
        }
        .sheet(isPresented: $showsPaperBuy) {
            PaperOrderTicketView(
                side: .buy,
                initialSecurity: security,
                initialName: displayName,
                onSubmitted: {}
            )
        }
        .appDetailChrome(
            title: Text(displayName),
            subtitle: Text("\(security.market.displayName) · \(security.code) · \(security.market.currencyCode)"),
            identifier: "stock"
        ) {
            HStack(spacing: 0) {
                AgentEntryButton(identifier: "header.action.agent.stock") {
                    showsAgentAnalysis = true
                }
                Button {
                    Task {
                        async let nextQuote: Void = loadQuote()
                        async let nextChart: Void = loadChart()
                        _ = await (nextQuote, nextChart)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(DesignTokens.acc)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("刷新"))
                .accessibilityIdentifier("detail.refresh")
            }
        }
        .navigationDestination(isPresented: $showsAgentAnalysis) {
            AgentAnalysisFlowView(security: security, name: displayName)
        }
    }

    // MARK: - Quote

    @ViewBuilder
    private var offerHeader: some View {
        if let quote {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        if let lastPrice = quote.lastPrice {
                            Text(Format.price(lastPrice, market: security.market))
                                .font(DesignTypography.number(size: 38, weight: .bold))
                                .foregroundStyle(UpDownColor.for_(quote.changePercent))
                                .accessibilityIdentifier("detail.quote.price")
                        }
                        if let change = quote.change {
                            Text(Format.change(change, market: security.market))
                                .font(DesignTypography.number(size: 13, weight: .semibold))
                                .foregroundStyle(UpDownColor.for_(change))
                        }
                        if let changePercent = quote.changePercent {
                            Text(Format.percent(changePercent))
                                .font(DesignTypography.number(size: 13, weight: .semibold))
                                .foregroundStyle(UpDownColor.for_(changePercent))
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 4) {
                        QuoteProvenanceLine(
                            observation: quote.observation,
                            presentation: quotePresentation
                        )
                        Text(quote.currencyCode)
                            .font(DesignTypography.number(size: 9, weight: .semibold))
                            .foregroundStyle(DesignTokens.fg3)
                    }
                    .frame(maxWidth: 190, alignment: .trailing)
                }

                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    ForEach(metrics(for: quote)) { item in
                        metricCell(item)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        } else if let loadError {
            LoadingErrorView(error: loadError) { Task { await loadQuote() } }
                .accessibilityIdentifier("load.state.\(quotePresentation.rawValue)")
                .padding(.horizontal, 16)
        } else {
            ProgressView()
                .tint(DesignTokens.acc)
                .frame(maxWidth: .infinity, minHeight: 120)
                .accessibilityIdentifier("load.state.loading")
        }
    }

    private struct Metric: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let value: String
        let color: Color
    }

    private func metrics(for quote: Quote) -> [Metric] {
        var result: [Metric] = []
        let market = security.market
        let standard = DesignTokens.fg

        func append(
            _ id: String,
            _ title: LocalizedStringKey,
            _ value: Double?,
            format: (Double) -> String,
            comparedToPreviousClose: Bool = false
        ) {
            guard let value, value.isFinite else { return }
            result.append(Metric(
                id: id,
                title: title,
                value: format(value),
                color: comparedToPreviousClose
                    ? UpDownColor.comparing(value, to: quote.prevClose)
                    : standard
            ))
        }

        append("open", "今开", quote.open, format: { Format.price($0, market: market) }, comparedToPreviousClose: true)
        append("high", "最高", quote.high, format: { Format.price($0, market: market) }, comparedToPreviousClose: true)
        append("low", "最低", quote.low, format: { Format.price($0, market: market) }, comparedToPreviousClose: true)
        append("previous-close", "昨收", quote.prevClose, format: { Format.price($0, market: market) })
        append("volume", "成交量", quote.volume, format: { Format.volumeInLots($0, market: market) })
        append("amount", "成交额", quote.amount, format: { Format.bigNumber($0) })
        append("turnover-rate", "换手率", quote.turnoverRate, format: { Format.rate($0) })
        append("amplitude", "振幅", quote.amplitude, format: { Format.rate($0) })
        append("volume-ratio", "量比", quote.volumeRatio, format: { Format.ratio($0) })
        append("pe", "市盈(动)", quote.peRatio, format: { Format.ratio($0) })
        append("pb", "市净率", quote.pbRatio, format: { Format.ratio($0) })
        append("market-cap", "总市值", quote.totalMarketCap, format: { Format.bigNumber($0) })
        return result
    }

    private func metricCell(_ item: Metric) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
            Text(item.value)
                .font(DesignTypography.number(size: 12, weight: .semibold))
                .foregroundStyle(item.color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail.metric.\(item.id)")
    }

    // MARK: - Chart

    private var availableTopModes: [ChartMode] {
        let kind = settings.dataSourceKind
        var modes: [ChartMode] = []
        if ChartCapabilityMatrix.supportsMinuteDays(1, market: security.market, mode: kind) {
            modes.append(.minute(days: 1))
        }
        if ChartCapabilityMatrix.supportsMinuteDays(5, market: security.market, mode: kind) {
            modes.append(.minute(days: 5))
        }
        for period in [KLinePeriod.day, .week, .month]
        where ChartCapabilityMatrix.supportsKLine(period: period, market: security.market, mode: kind) {
            modes.append(.kline(period))
        }
        return modes
    }

    private var availableMinutePeriods: [KLinePeriod] {
        [KLinePeriod.min1, .min5, .min15, .min30, .min60, .min120]
            .filter {
                ChartCapabilityMatrix.supportsKLine(
                    period: $0,
                    market: security.market,
                    mode: settings.dataSourceKind
                )
            }
    }

    private var chartModeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableTopModes, id: \.identifier) { mode in
                    chartChip(title: LocalizedStringKey(mode.title), mode: mode)
                }
                if !availableMinutePeriods.isEmpty {
                    Menu {
                        ForEach(availableMinutePeriods) { period in
                            Button(LocalizedStringKey(period.rawValue)) {
                                chartMode = .kline(period)
                            }
                        }
                    } label: {
                        let isSelected: Bool = {
                            if case .kline(let period) = chartMode { return period.isIntraday }
                            return false
                        }()
                        HStack(spacing: 3) {
                            Text(isSelected ? LocalizedStringKey(chartMode.title) : "chart.period.minute")
                            Image(systemName: "chevron.down")
                        }
                        .font(DesignTypography.text(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? DesignTokens.accInk : DesignTokens.fg2)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(isSelected ? DesignTokens.acc : DesignTokens.raised)
                        .clipShape(Capsule())
                    }
                    .accessibilityIdentifier("detail.period.intraday")
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chartChip(title: LocalizedStringKey, mode: ChartMode) -> some View {
        let isSelected = chartMode == mode
        return Button {
            chartMode = mode
        } label: {
            Text(title)
                .font(DesignTypography.text(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? DesignTokens.accInk : DesignTokens.fg2)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(isSelected ? DesignTokens.acc : DesignTokens.raised)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("detail.period.\(mode.identifier)")
    }

    private var chartSection: some View {
        VStack(spacing: 10) {
            chartModeBar
            Group {
                if let chartError {
                    LoadingErrorView(error: chartError) { Task { await loadChart() } }
                } else {
                    switch chartMode {
                    case .minute(let days):
                        if let minute = minuteData[days] {
                            MinuteChartView(chart: minute)
                        } else {
                            ProgressView().tint(DesignTokens.acc)
                        }
                    case .kline(let period):
                        if let bars = klineData[klineKey(period)] {
                            KLineChartView(
                                bars: bars,
                                market: security.market,
                                mainIndicator: .ma,
                                subIndicator: .volume
                            )
                        } else {
                            ProgressView().tint(DesignTokens.acc)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260)

            if case .minute(let days) = chartMode,
               minuteData[days]?.freshness() == .stale {
                Label("分时数据已过期", systemImage: "exclamationmark.triangle.fill")
                    .font(DesignTypography.text(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 12)
        .task(id: "\(chartMode.title)-\(settings.dataSourceRaw)") {
            ensureSupportedChartSelection()
            await loadChart()
        }
    }

    private func ensureSupportedChartSelection() {
        let kind = settings.dataSourceKind
        switch chartMode {
        case .minute(let days):
            if !ChartCapabilityMatrix.supportsMinuteDays(days, market: security.market, mode: kind) {
                selectFirstSupportedChartMode()
            }
        case .kline(let period):
            if !ChartCapabilityMatrix.supportsKLine(period: period, market: security.market, mode: kind) {
                selectFirstSupportedChartMode()
            }
        }
    }

    private func selectFirstSupportedChartMode() {
        if let mode = availableTopModes.first {
            chartMode = mode
        } else if let period = availableMinutePeriods.first {
            chartMode = .kline(period)
        }
    }

    private func adjustment(for period: KLinePeriod) -> KLineAdjust {
        guard !period.isIntraday else { return .none }
        let supported = ChartCapabilityMatrix.supportedAdjustments(
            period: period,
            market: security.market,
            mode: settings.dataSourceKind
        )
        if supported.contains(.qfq) { return .qfq }
        return supported.first ?? .none
    }

    private func klineKey(_ period: KLinePeriod) -> String {
        "\(period.rawValue)-\(adjustment(for: period).rawValue)"
    }

    // MARK: - Loading

    private func loadQuote() async {
        let source = settings.dataSourceRaw
        isQuoteLoading = quote == nil
        defer { if settings.dataSourceRaw == source { isQuoteLoading = false } }
        do {
            let snapshots = try await settings.repository.quotes(for: [security])
            guard let newQuote = snapshots.first(where: { $0.security == security }) else {
                throw DataSourceError.badResponse("missing quote for \(security.id)")
            }
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            quote = newQuote
            loadError = nil
        } catch {
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            if quote == nil { loadError = error }
        }
    }

    private func loadChart() async {
        let mode = chartMode
        let source = settings.dataSourceRaw
        let kind = settings.dataSourceKind
        do {
            switch mode {
            case .minute(let days):
                guard ChartCapabilityMatrix.supportsMinuteDays(days, market: security.market, mode: kind) else {
                    throw DataSourceError.unsupported(
                        capability: days > 1 ? "五日分时" : "分时",
                        provider: settings.repository.name
                    )
                }
                let chart = try await settings.repository.minuteChart(for: security, days: days)
                let sanitized = MinuteChart(
                    prevClose: chart.prevClose,
                    points: ChartSeriesSanitizer.sanitizeMinutePoints(chart.points),
                    market: chart.market
                )
                guard !Task.isCancelled, chartMode == mode, settings.dataSourceRaw == source else { return }
                minuteData[days] = sanitized
            case .kline(let period):
                guard ChartCapabilityMatrix.supportsKLine(period: period, market: security.market, mode: kind) else {
                    throw DataSourceError.unsupported(
                        capability: "\(period.rawValue)K线",
                        provider: settings.repository.name
                    )
                }
                let selectedAdjustment = adjustment(for: period)
                let bars = try await settings.repository.kline(
                    for: security,
                    period: period,
                    count: 90,
                    adjust: selectedAdjustment
                )
                let sanitized = ChartSeriesSanitizer.sanitizeBars(bars)
                guard !Task.isCancelled, chartMode == mode, settings.dataSourceRaw == source else { return }
                klineData["\(period.rawValue)-\(selectedAdjustment.rawValue)"] = sanitized
            }
            chartError = nil
        } catch {
            guard !Task.isCancelled, chartMode == mode, settings.dataSourceRaw == source else { return }
            chartError = error
        }
    }

    private var detailActionBar: some View {
        HStack(spacing: 10) {
            Button {
                watchlist.toggle(security: security, name: displayName)
            } label: {
                Label(
                    watchlist.contains(security) ? "移出自选" : "加入自选",
                    systemImage: watchlist.contains(security) ? "star.fill" : "star"
                )
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(watchlist.contains(security) ? DesignTokens.acc : DesignTokens.fg)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(DesignTokens.raised)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detail.watchlist.toggle")

            Button {
                showsPaperBuy = true
            } label: {
                Label("模拟买入", systemImage: "cart.badge.plus")
                    .font(DesignTypography.text(size: 13, weight: .bold))
                    .foregroundStyle(DesignTokens.accInk)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(DesignTokens.acc)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detail.action.paper-buy")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(DesignTokens.panel)
        .overlay(alignment: .top) { AppHairlineDivider() }
    }
}

private struct QuoteProvenanceLine: View {
    let observation: SourceObservation?
    let presentation: LoadPresentationState

    var body: some View {
        HStack(spacing: 4) {
            Text("来源")
            if let observation {
                Text(LocalizedStringKey(observation.source.displayName))
            } else {
                Text("未知")
            }
            Text("/")
            if let observedAt = observation?.observedAt {
                Text(observedAt.formatted(date: .omitted, time: .shortened))
            } else {
                Text("观测时间未知")
            }
            if let degradationTitle {
                Text(degradationTitle)
                    .foregroundStyle(DesignTokens.amber)
            }
        }
        .font(DesignTypography.text(size: 9, weight: .medium))
        .foregroundStyle(DesignTokens.fg3)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("load.state.\(presentation.rawValue)")
    }

    private var degradationTitle: LocalizedStringKey? {
        switch presentation {
        case .cached: return "缓存"
        case .delayed: return "延迟"
        case .stale: return "过期"
        case .offline: return "离线"
        case .loading, .fresh, .unsupported, .failed: return nil
        }
    }
}

// MARK: - Order book / trades

private struct OrderBookTickSection: View {
    let security: SecurityID
    let prevClose: Double?

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase

    enum Mode: String, CaseIterable, Identifiable {
        case book = "五档"
        case tick = "明细"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .book
    @State private var orderBook: OrderBook?
    @State private var orderBookError: Error?
    @State private var orderBookLoaded = false
    @State private var ticks: [TickTrade] = []
    @State private var tickError: Error?
    @State private var ticksLoaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            textTabs
            if mode == .book { bookView } else { tickView }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .task(id: "\(mode.rawValue)-\(settings.dataSourceRaw)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            if mode == .book {
                await loadOrderBook()
            } else {
                await loadTicks()
            }
        }
    }

    private var textTabs: some View {
        HStack(spacing: 20) {
            ForEach(Mode.allCases) { item in
                Button {
                    mode = item
                } label: {
                    VStack(spacing: 5) {
                        Text(LocalizedStringKey(item.rawValue))
                            .font(DesignTypography.text(size: 13, weight: .semibold))
                            .foregroundStyle(mode == item ? DesignTokens.fg : DesignTokens.fg3)
                        Rectangle()
                            .fill(mode == item ? DesignTokens.acc : DesignTokens.line)
                            .frame(height: 2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == item ? .isSelected : [])
                .accessibilityIdentifier("detail.depth.\(item == .book ? "book" : "trades")")
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var bookView: some View {
        if let orderBook, !orderBook.isEmpty {
            let maximum = max(
                (orderBook.asks + orderBook.bids).map(\.volume).max() ?? 1,
                1
            )
            VStack(spacing: 2) {
                ForEach(Array(orderBook.asks.enumerated()).reversed(), id: \.offset) { index, level in
                    bookRow(label: "卖\(index + 1)", level: level, maximumVolume: maximum, isBid: false)
                }
                AppHairlineDivider()
                ForEach(Array(orderBook.bids.enumerated()), id: \.offset) { index, level in
                    bookRow(label: "买\(index + 1)", level: level, maximumVolume: maximum, isBid: true)
                }
            }
        } else if let orderBookError {
            LoadingErrorView(error: orderBookError) { Task { await loadOrderBook() } }
        } else if !orderBookLoaded {
            ProgressView().tint(DesignTokens.acc).frame(maxWidth: .infinity, minHeight: 80)
        } else {
            DataUnavailableView(
                message: "该证券无五档盘口数据",
                hint: security.market == .hk || security.market == .us
                    ? "港股/美股五档需 Level-2 行情，无公开数据源"
                    : "指数无盘口；个股请切换到支持五档的数据源"
            )
            .accessibilityIdentifier("detail.depth.unsupported")
        }
    }

    private func bookRow(
        label: LocalizedStringKey,
        level: OrderBook.Level,
        maximumVolume: Double,
        isBid: Bool
    ) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .trailing) {
                Rectangle()
                    .fill((isBid ? UpDownColor.up : UpDownColor.down).opacity(0.1))
                    .frame(width: proxy.size.width * CGFloat(level.volume / maximumVolume))
                HStack(spacing: 8) {
                    Text(label)
                        .foregroundStyle(DesignTokens.fg3)
                        .frame(width: 34, alignment: .leading)
                    Text(Format.price(level.price, market: security.market))
                        .foregroundStyle(UpDownColor.comparing(level.price, to: prevClose))
                    Spacer()
                    Text(Format.bigNumber(level.volume / 100))
                        .foregroundStyle(DesignTokens.fg)
                }
                .font(DesignTypography.number(size: 11, weight: .medium))
                .padding(.horizontal, 4)
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var tickView: some View {
        if security.market == .hk || security.market == .us || security.isIndex {
            DataUnavailableView(
                message: "该市场无可靠免费逐笔成交",
                hint: "港股/美股逐笔需授权行情，不会用零值列表伪装"
            )
        } else if let tickError {
            LoadingErrorView(error: tickError) { Task { await loadTicks() } }
        } else if ticks.isEmpty {
            if ticksLoaded {
                DataUnavailableView(message: "暂无成交明细")
            } else {
                ProgressView().tint(DesignTokens.acc).frame(maxWidth: .infinity, minHeight: 80)
            }
        } else {
            VStack(spacing: 3) {
                ForEach(ticks.prefix(20)) { tick in
                    HStack(spacing: 8) {
                        Text(tick.time).foregroundStyle(DesignTokens.fg3)
                        Text(Format.price(tick.price, market: security.market))
                            .foregroundStyle(UpDownColor.comparing(tick.price, to: prevClose))
                        Spacer()
                        Text(Format.bigNumber(tick.volume)).foregroundStyle(DesignTokens.fg)
                        directionText(tick.direction)
                    }
                    .font(DesignTypography.number(size: 11, weight: .medium))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func directionText(_ direction: TickTrade.Direction) -> some View {
        switch direction {
        case .buy: return Text("买").foregroundStyle(UpDownColor.up)
        case .sell: return Text("卖").foregroundStyle(UpDownColor.down)
        case .neutral: return Text("—").foregroundStyle(DesignTokens.flat)
        }
    }

    private func loadTicks() async {
        let source = settings.dataSourceRaw
        do {
            let result = try await settings.repository.tickTrades(for: security)
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            ticks = result
            tickError = nil
        } catch {
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            ticks = []
            tickError = error
        }
        ticksLoaded = true
    }

    private func loadOrderBook() async {
        let source = settings.dataSourceRaw
        do {
            let result = try await settings.repository.quoteDetail(for: security)
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            orderBook = result.1
            orderBookError = nil
        } catch {
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            orderBook = nil
            orderBookError = error
        }
        orderBookLoaded = true
    }
}

// MARK: - Deferred sections

private struct FundFlowSection: View {
    let security: SecurityID

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var flow: FundFlowToday?
    @State private var flowError: Error?
    @State private var loaded = false

    private var supportsFundFlow: Bool {
        MarketExtendedCapability.stockFundFlow.isAvailable(on: security.market)
    }

    private var rows: [(id: String, title: LocalizedStringKey, value: Double)] {
        guard let flow else { return [] }
        let candidates: [(String, LocalizedStringKey, Double?)] = [
            ("ultra-large", "超大单", flow.ultraLargeNet),
            ("large", "大单", flow.largeNet),
            ("medium", "中单", flow.mediumNet),
            ("small", "小单", flow.smallNet),
        ]
        return candidates.compactMap { id, title, value -> (String, LocalizedStringKey, Double)? in
            guard let value, value.isFinite else { return nil }
            return (id, title, value)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("资金流向")
            if !supportsFundFlow {
                DataUnavailableView(
                    message: LocalizedStringKey(MarketExtendedCapability.stockFundFlow.unavailableReasonKey)
                )
            } else if let flowError {
                LoadingErrorView(error: flowError) { Task { await load() } }
            } else if !loaded {
                ProgressView().tint(DesignTokens.acc).frame(maxWidth: .infinity, minHeight: 80)
            } else if rows.isEmpty {
                DataUnavailableView(message: "暂无资金流数据")
            } else {
                let maximum = max(rows.map { abs($0.value) }.max() ?? 1, 1)
                VStack(spacing: 8) {
                    ForEach(rows, id: \.id) { row in
                        divergingRow(row, maximum: maximum)
                    }
                }
                if let flow, flow.source != nil || flow.observedAt != nil {
                    HStack(spacing: 8) {
                        if let source = flow.source { Text(LocalizedStringKey(source.displayName)) }
                        if let observedAt = flow.observedAt {
                            Text(observedAt.formatted(date: .omitted, time: .shortened))
                        }
                    }
                    .font(DesignTypography.text(size: 9, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .task(id: "\(settings.dataSourceRaw)-\(security.id)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            guard supportsFundFlow else { loaded = true; return }
            await load()
        }
    }

    private func divergingRow(
        _ row: (id: String, title: LocalizedStringKey, value: Double),
        maximum: Double
    ) -> some View {
        HStack(spacing: 8) {
            Text(row.title)
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg2)
                .frame(width: 48, alignment: .leading)
            GeometryReader { proxy in
                let half = proxy.size.width / 2
                let length = half * CGFloat(abs(row.value) / maximum)
                ZStack {
                    Rectangle()
                        .fill(DesignTokens.line2)
                        .frame(width: 1)
                    Rectangle()
                        .fill(UpDownColor.for_(row.value).opacity(0.55))
                        .frame(width: length, height: 8)
                        .offset(x: row.value >= 0 ? length / 2 : -length / 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 18)
            Text(Format.bigNumber(row.value))
                .font(DesignTypography.number(size: 10, weight: .semibold))
                .foregroundStyle(UpDownColor.for_(row.value))
                .frame(width: 72, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail.fund-flow.\(row.id)")
    }

    private func load() async {
        let source = settings.dataSourceRaw
        do {
            let result = try await settings.repository.fundFlow(for: security)
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            flow = result
            flowError = nil
        } catch {
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            flow = nil
            flowError = error
        }
        loaded = true
    }
}

private struct F10ProfileSection: View {
    let security: SecurityID

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var profile: StockProfile?
    @State private var profileError: Error?
    @State private var loaded = false

    private var supportsProfile: Bool {
        MarketExtendedCapability.companyProfile.isAvailable(on: security.market)
    }

    private var fields: [(id: String, title: LocalizedStringKey, value: String)] {
        guard let profile else { return [] }
        var result: [(String, LocalizedStringKey, String)] = []
        if let value = profile.industry, !value.isEmpty { result.append(("industry", "所属行业", value)) }
        if let value = profile.listingDate, !value.isEmpty { result.append(("listing-date", "上市时间", value)) }
        append(profile.totalShares, id: "total-shares", title: "总股本", format: Format.bigNumber, to: &result)
        append(profile.floatShares, id: "float-shares", title: "流通股本", format: Format.bigNumber, to: &result)
        append(profile.totalMarketCap, id: "market-cap", title: "总市值", format: Format.bigNumber, to: &result)
        append(profile.floatMarketCap, id: "float-market-cap", title: "流通市值", format: Format.bigNumber, to: &result)
        append(profile.eps, id: "eps", title: "每股收益", format: { Format.ratio($0, decimals: 4) }, to: &result)
        append(profile.bvps, id: "bvps", title: "每股净资产", format: { Format.ratio($0) }, to: &result)
        append(profile.roe, id: "roe", title: "净资产收益率", format: Format.rate, to: &result)
        append(profile.revenue, id: "revenue", title: "营业收入", format: Format.bigNumber, to: &result)
        append(profile.revenueYoY, id: "revenue-yoy", title: "营收同比", format: Format.rate, to: &result)
        append(profile.netProfit, id: "net-profit", title: "净利润", format: Format.bigNumber, to: &result)
        append(profile.netProfitYoY, id: "profit-yoy", title: "净利同比", format: Format.rate, to: &result)
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("F10 资料")
            if !supportsProfile {
                DataUnavailableView(
                    message: LocalizedStringKey(MarketExtendedCapability.companyProfile.unavailableReasonKey)
                )
            } else if let profileError {
                LoadingErrorView(error: profileError) { Task { await load() } }
            } else if !loaded {
                ProgressView().tint(DesignTokens.acc).frame(maxWidth: .infinity, minHeight: 80)
            } else if fields.isEmpty {
                DataUnavailableView(message: "暂无概况数据")
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    ForEach(fields, id: \.id) { field in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(field.title)
                                .font(DesignTypography.text(size: 10, weight: .medium))
                                .foregroundStyle(DesignTokens.fg3)
                            Text(field.value)
                                .font(DesignTypography.number(size: 11, weight: .semibold))
                                .foregroundStyle(DesignTokens.fg)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("detail.f10.\(field.id)")
                    }
                }
                if let source = profile?.source {
                    Text(LocalizedStringKey(source.displayName))
                        .font(DesignTypography.text(size: 9, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .task(id: "\(settings.dataSourceRaw)-\(security.id)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            guard supportsProfile else { loaded = true; return }
            await load()
        }
    }

    private func append(
        _ value: Double?,
        id: String,
        title: LocalizedStringKey,
        format: (Double) -> String,
        to result: inout [(String, LocalizedStringKey, String)]
    ) {
        guard let value, value.isFinite else { return }
        result.append((id, title, format(value)))
    }

    private func load() async {
        let source = settings.dataSourceRaw
        do {
            let result = try await settings.repository.profile(for: security)
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            profile = result
            profileError = nil
        } catch {
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            profile = nil
            profileError = error
        }
        loaded = true
    }
}

private struct StockNewsSection: View {
    let security: SecurityID

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var items: [NewsItem] = []
    @State private var newsError: Error?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("个股新闻")
            if let newsError {
                LoadingErrorView(error: newsError) { Task { await load() } }
            } else if !loaded {
                ProgressView().tint(DesignTokens.acc).frame(maxWidth: .infinity, minHeight: 80)
            } else if items.isEmpty {
                DataUnavailableView(message: "暂无相关新闻")
            } else {
                VStack(spacing: 0) {
                    ForEach(items.prefix(10)) { item in
                        Group {
                            if let url = item.url {
                                Link(destination: url) { newsRow(item) }
                            } else {
                                newsRow(item)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("detail.news.\(item.id)")
                        AppHairlineDivider()
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityIdentifier("detail.stockNews")
        .task(id: "\(security.id)-\(settings.dataSourceRaw)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            await load()
        }
    }

    private func newsRow(_ item: NewsItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let publishedAt = item.publishedAt {
                Text(publishedAt.formatted(date: .omitted, time: .shortened))
                    .font(DesignTypography.number(size: 9, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(width: 44, alignment: .leading)
            }
            Text(item.title)
                .font(DesignTypography.text(size: 12, weight: .medium))
                .foregroundStyle(DesignTokens.fg)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
    }

    private func load() async {
        let source = settings.dataSourceRaw
        do {
            let result = try await settings.repository.news(for: security, count: 10)
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            items = result
            newsError = nil
        } catch {
            guard !Task.isCancelled, settings.dataSourceRaw == source else { return }
            items = []
            newsError = error
        }
        loaded = true
    }
}
