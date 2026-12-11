import SwiftUI

// MARK: - Order book / trades

struct OrderBookTickSection: View {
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

struct FundFlowSection: View {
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

struct F10ProfileSection: View {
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

struct StockNewsSection: View {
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
