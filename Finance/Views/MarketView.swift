import SwiftUI

/// Dense market discovery surface backed exclusively by `AppSettings.repository`.
struct MarketView: View {
    enum Page: String, CaseIterable, Identifiable {
        case shsz = "沪深"
        case board = "板块"
        case hk = "港股"
        case us = "美股"

        var id: String { identifier }

        var identifier: String {
            switch self {
            case .shsz: return "shsz"
            case .board: return "board"
            case .hk: return "hk"
            case .us: return "us"
            }
        }
    }

    @State private var page: Page = .shsz
    @State private var showsAgent = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                scopeChips

                switch page {
                case .shsz:
                    MarketRankingPage(scope: .shsz, indexSecurities: MarketIndexCatalog.aShare)
                case .board:
                    BoardListView(embedded: true)
                case .hk:
                    MarketRankingPage(scope: .hk, indexSecurities: MarketIndexCatalog.hongKong)
                case .us:
                    MarketRankingPage(scope: .us, indexSecurities: MarketIndexCatalog.unitedStates)
                }
            }
            .background(DesignTokens.bg)
            .appRootChrome(section: .markets) {
                AgentEntryButton(identifier: "header.action.agent.markets") {
                    showsAgent = true
                }
            }
            .navigationDestination(isPresented: $showsAgent) {
                AgentCodeInputView()
            }
        }
    }

    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(Page.allCases) { candidate in
                    MarketSelectionChip(
                        title: LocalizedStringKey(candidate.rawValue),
                        isSelected: page == candidate,
                        identifier: "market.scope.\(candidate.identifier)"
                    ) {
                        page = candidate
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 7)
        .background(DesignTokens.bg)
    }
}

// MARK: - Single-market ranking

struct MarketRankingPage: View {
    private struct IndexRoute: Hashable {
        let security: SecurityID
        let name: String
    }

    let scope: RankingScope
    let indexSecurities: [SecurityID]

    @EnvironmentObject private var settings: AppSettings
    @State private var indexQuotes: [Quote] = []
    @State private var ranking: [Quote] = []
    @State private var rankingType: RankingType = .gainers
    @State private var loadError: Error?
    @State private var isLoading = true
    @State private var didLoad = false
    @State private var loadedScope: RankingScope?
    @State private var loadedRankingType: RankingType?
    @State private var selectedIndexRoute: IndexRoute?
    @State private var indexError: Error?
    @State private var indexIsLoading = true
    @State private var indexDidLoad = false

    private var presentation: LoadPresentationState {
        LoadPresentationState.resolve(
            hasValue: !ranking.isEmpty,
            isLoading: isLoading,
            observation: ranking.compactMap(\.observation).first,
            error: loadError
        )
    }

    private var indexPresentation: LoadPresentationState {
        LoadPresentationState.resolve(
            hasValue: !indexQuotes.isEmpty,
            isLoading: indexIsLoading,
            observation: indexQuotes.compactMap(\.observation).first,
            error: indexError
        )
    }

    var body: some View {
        List {
            if !indexQuotes.isEmpty {
                indexStrip.marketListRow(EdgeInsets(top: 4, leading: 12, bottom: 9, trailing: 12))
            } else if indexIsLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .accessibilityIdentifier("load.state.market.indices.loading")
                    .marketListRow(EdgeInsets(top: 4, leading: 12, bottom: 9, trailing: 12))
            } else if let indexError {
                LoadingErrorView(error: indexError) { Task { await load() } }
                    .accessibilityIdentifier("load.state.market.indices.\(indexPresentation.rawValue)")
                    .marketListRow(EdgeInsets(top: 4, leading: 12, bottom: 9, trailing: 12))
            } else if indexDidLoad {
                Text("暂无数据")
                    .font(DesignTypography.text(size: 12))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .accessibilityIdentifier("load.state.market.indices.empty")
                    .marketListRow(EdgeInsets(top: 4, leading: 12, bottom: 9, trailing: 12))
            }

            rankingChips.marketListRow(EdgeInsets(top: 2, leading: 12, bottom: 8, trailing: 12))
            rankingHeader.marketListRow()

            if isLoading, ranking.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("load.state.loading")
                    .marketListRow()
            } else if let loadError, ranking.isEmpty {
                LoadingErrorView(error: loadError) { Task { await load() } }
                    .accessibilityIdentifier("load.state.\(presentation.rawValue)")
                    .marketListRow()
            } else if didLoad, ranking.isEmpty {
                Text("暂无数据")
                    .font(DesignTypography.text(size: 12))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("load.state.market.ranking.empty")
                    .marketListRow()
            } else {
                ForEach(Array(ranking.enumerated()), id: \.element.id) { index, quote in
                    QuoteNavigationLink(security: quote.security, name: quote.name) {
                        MarketRankingRow(rank: index + 1, quote: quote)
                    }
                    .accessibilityIdentifier("market.ranking.row.\(quote.security.id)")
                    .marketListRow()
                }
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .navigationDestination(item: $selectedIndexRoute) { route in
            LazyView(StockDetailView(security: route.security, name: route.name))
        }
        .refreshable { await load() }
        .task(id: "\(scope.rawValue)-\(rankingType.rawValue)-\(settings.dataSourceRaw)") {
            await load()
        }
    }

    private var indexStrip: some View {
        HStack(spacing: 0) {
            ForEach(indexQuotes) { quote in
                Button {
                    selectedIndexRoute = IndexRoute(security: quote.security, name: quote.name)
                } label: {
                    MarketIndexTile(quote: quote)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("market.index.\(quote.security.id)")

                if quote.id != indexQuotes.last?.id {
                    Rectangle()
                        .fill(DesignTokens.line)
                        .frame(width: 1, height: 43)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(DesignTokens.panel)
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .stroke(DesignTokens.line, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var rankingChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(RankingType.marketDiscoveryCases) { type in
                    MarketSelectionChip(
                        title: LocalizedStringKey(type.rawValue),
                        isSelected: rankingType == type,
                        identifier: "market.ranking.\(type.marketIdentifier)"
                    ) {
                        rankingType = type
                    }
                }
            }
        }
    }

    private var rankingHeader: some View {
        MarketQuoteTableHeader(identifier: "market.ranking.table.header")
    }

    private func load() async {
        let targetScope = scope
        let targetType = rankingType
        let scopeChanged = loadedScope != targetScope
        if scopeChanged {
            indexQuotes = []
            indexError = nil
            indexDidLoad = false
            ranking = []
            didLoad = false
            loadedScope = targetScope
        }
        if scopeChanged || loadedRankingType != targetType {
            ranking = []
            loadError = nil
            didLoad = false
            loadedRankingType = targetType
        }
        isLoading = true
        indexIsLoading = true

        let repository = settings.repository
        async let indexTask = repository.quotes(for: indexSecurities)
        async let rankingTask = repository.ranking(type: targetType, scope: targetScope, count: 50)

        do {
            let fetchedIndices = try await indexTask
            guard !Task.isCancelled, scope == targetScope else { return }
            indexQuotes = fetchedIndices
            indexError = nil
        } catch {
            guard !Task.isCancelled, scope == targetScope else { return }
            if indexQuotes.isEmpty { indexError = error }
        }
        indexDidLoad = true
        indexIsLoading = false

        do {
            let result = try await rankingTask
            guard !Task.isCancelled, scope == targetScope, rankingType == targetType else { return }
            ranking = result
            loadError = nil
        } catch {
            guard !Task.isCancelled, scope == targetScope, rankingType == targetType else { return }
            ranking = []
            loadError = error
        }
        didLoad = true
        isLoading = false
    }
}

// MARK: - Boards

struct BoardListView: View {
    var embedded = false

    @EnvironmentObject private var settings: AppSettings
    @State private var kind: BoardKind = .industry
    @State private var boards: [BoardItem] = []
    @State private var loadError: Error?
    @State private var isLoading = true
    @State private var didLoad = false
    @State private var loadedKind: BoardKind?

    private var presentation: LoadPresentationState {
        LoadPresentationState.resolve(
            hasValue: !boards.isEmpty,
            isLoading: isLoading,
            observation: nil,
            error: loadError
        )
    }

    var body: some View {
        if embedded {
            content
        } else {
            content.appDetailChrome(
                title: Text("板块排行"),
                subtitle: Text("市场"),
                identifier: "boards"
            )
        }
    }

    private var content: some View {
        List {
            boardKindChips.marketListRow(EdgeInsets(top: 4, leading: 12, bottom: 9, trailing: 12))
            boardHeader.marketListRow()

            if isLoading, boards.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("load.state.loading")
                    .marketListRow()
            } else if let loadError, boards.isEmpty {
                LoadingErrorView(error: loadError) { Task { await load() } }
                    .accessibilityIdentifier("load.state.\(presentation.rawValue)")
                    .marketListRow()
            } else if didLoad, boards.isEmpty {
                Text("暂无数据")
                    .font(DesignTypography.text(size: 12))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("load.state.market.board.empty")
                    .marketListRow()
            } else {
                ForEach(boards) { board in
                    NavigationLink {
                        BoardDetailView(board: board)
                    } label: {
                        BoardRankingRow(board: board)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("market.board.row.\(board.code)")
                    .marketListRow()
                }
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .refreshable { await load() }
        .task(id: "\(kind.rawValue)-\(settings.dataSourceRaw)") { await load() }
    }

    private var boardKindChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(BoardKind.allCases) { candidate in
                    MarketSelectionChip(
                        title: LocalizedStringKey(candidate.rawValue),
                        isSelected: kind == candidate,
                        identifier: "market.board.kind.\(candidate.marketIdentifier)"
                    ) {
                        kind = candidate
                    }
                }
            }
        }
    }

    private var boardHeader: some View {
        HStack(spacing: 8) {
            Text("名称")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("涨跌幅")
                .frame(width: 72, alignment: .trailing)
        }
        .font(DesignTypography.text(size: 9, weight: .semibold))
        .foregroundStyle(DesignTokens.fg3)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("market.board.table.header")
    }

    private func load() async {
        let target = kind
        if loadedKind != target {
            boards = []
            loadError = nil
            didLoad = false
            loadedKind = target
        }
        isLoading = true
        do {
            let result = try await settings.repository.boards(kind: target)
            guard !Task.isCancelled, kind == target else { return }
            boards = result
            loadError = nil
        } catch {
            guard !Task.isCancelled, kind == target else { return }
            boards = []
            loadError = error
        }
        didLoad = true
        isLoading = false
    }
}

struct BoardDetailView: View {
    let board: BoardItem

    @EnvironmentObject private var settings: AppSettings
    @State private var quotes: [Quote] = []
    @State private var loadError: Error?
    @State private var isLoading = true
    @State private var didLoad = false

    private var presentation: LoadPresentationState {
        LoadPresentationState.resolve(
            hasValue: !quotes.isEmpty,
            isLoading: isLoading,
            observation: quotes.compactMap(\.observation).first,
            error: loadError
        )
    }

    var body: some View {
        List {
            MarketQuoteTableHeader(identifier: "market.board.detail.table.header")
                .marketListRow()

            if isLoading, quotes.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("load.state.loading")
                    .marketListRow()
            } else if let loadError, quotes.isEmpty {
                LoadingErrorView(error: loadError) { Task { await load() } }
                    .accessibilityIdentifier("load.state.\(presentation.rawValue)")
                    .marketListRow()
            } else if didLoad, quotes.isEmpty {
                Text("暂无数据")
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .marketListRow()
            } else {
                ForEach(Array(quotes.enumerated()), id: \.element.id) { index, quote in
                    QuoteNavigationLink(security: quote.security, name: quote.name) {
                        MarketRankingRow(rank: index + 1, quote: quote)
                    }
                    .accessibilityIdentifier("market.board.stock.\(quote.security.id)")
                    .marketListRow()
                }
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
        .refreshable { await load() }
        .task(id: "\(board.code)-\(settings.dataSourceRaw)") { await load() }
        .appDetailChrome(
            title: Text(board.name),
            subtitle: Text("板块"),
            identifier: "board-detail"
        )
    }

    private func load() async {
        isLoading = true
        do {
            quotes = try await settings.repository.boardStocks(boardCode: board.code, count: 50)
            loadError = nil
        } catch {
            guard !Task.isCancelled else { return }
            quotes = []
            loadError = error
        }
        didLoad = true
        isLoading = false
    }
}

// MARK: - Presentation components

private struct MarketQuoteTableHeader: View {
    let identifier: String

    var body: some View {
        HStack(spacing: 8) {
            Text("#")
                .frame(width: 28, alignment: .leading)
            Text("名称")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("最新价")
                .frame(width: 72, alignment: .trailing)
            Text("涨跌幅")
                .frame(width: 70, alignment: .trailing)
        }
        .font(DesignTypography.text(size: 9, weight: .semibold))
        .foregroundStyle(DesignTokens.fg3)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

private struct MarketMovementBand: View {
    let changePercent: Double?

    var body: some View {
        if let changePercent, changePercent != 0 {
            GeometryReader { proxy in
                LinearGradient(
                    colors: [
                        UpDownColor.for_(changePercent).opacity(0.24),
                        UpDownColor.for_(changePercent).opacity(0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: max(3, proxy.size.width * min(abs(changePercent) / 10, 1) * 0.28))
            }
            .accessibilityHidden(true)
        }
    }
}

private struct MarketSelectionChip: View {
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
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct MarketIndexTile: View {
    let quote: Quote

    var body: some View {
        VStack(spacing: 3) {
            Text(quote.name)
                .font(DesignTypography.text(size: 9, weight: .medium))
                .foregroundStyle(DesignTokens.fg2)
                .lineLimit(1)
            if let price = quote.lastPrice {
                Text(Format.price(price, market: quote.security.market))
                    .font(DesignTypography.number(size: 13, weight: .bold))
                    .foregroundStyle(UpDownColor.for_(quote.changePercent))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let changePercent = quote.changePercent {
                HStack(spacing: 2) {
                    Image(systemName: quoteDirectionSymbol(for: changePercent))
                        .font(DesignTypography.text(size: 7, weight: .bold))
                    Text(Format.percent(changePercent))
                        .font(DesignTypography.number(size: 9, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(UpDownColor.for_(changePercent))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(quote.name))
        .accessibilityValue(Text(indexAccessibilityValue))
    }

    private var indexAccessibilityValue: String {
        [
            quote.lastPrice.map { Format.price($0, market: quote.security.market) },
            quote.changePercent.map { Format.percent($0) },
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}

private struct MarketRankingRow: View {
    let rank: Int
    let quote: Quote

    var body: some View {
        HStack(spacing: 8) {
            Text(rankText)
                .font(DesignTypography.number(size: 10, weight: .bold))
                .foregroundStyle(DesignTokens.fg3)
                .frame(width: 28, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(alignment: .leading, spacing: 2) {
                Text(quote.name)
                    .font(DesignTypography.text(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                Text(quote.security.code)
                    .font(DesignTypography.number(size: 9, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if let price = quote.lastPrice {
                    Text(Format.price(price, market: quote.security.market))
                }
            }
            .font(DesignTypography.number(size: 11, weight: .semibold))
            .foregroundStyle(DesignTokens.fg)
            .frame(width: 72, alignment: .trailing)
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            HStack(spacing: 3) {
                if let changePercent = quote.changePercent {
                    Image(systemName: quoteDirectionSymbol(for: changePercent))
                        .font(DesignTypography.text(size: 8, weight: .bold))
                    Text(Format.percent(changePercent))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .font(DesignTypography.number(size: 11, weight: .bold))
            .foregroundStyle(UpDownColor.for_(quote.changePercent))
            .frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(alignment: .leading) {
            MarketMovementBand(changePercent: quote.changePercent)
        }
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(rankText), \(quote.name), \(quote.security.code)"))
        .accessibilityValue(Text(rowAccessibilityValue))
    }

    private var rankText: String {
        rank.formatted(.number.precision(.integerLength(2)))
    }

    private var rowAccessibilityValue: String {
        [
            quote.lastPrice.map { Format.price($0, market: quote.security.market) },
            quote.changePercent.map { Format.percent($0) },
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}

private struct BoardRankingRow: View {
    let board: BoardItem

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(board.name)
                    .font(DesignTypography.text(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                if let leader = board.leaderName {
                    HStack(spacing: 4) {
                        Text("领涨")
                        Text(leader)
                        if let leaderChange = board.leaderChangePercent {
                            Text(Format.percent(leaderChange))
                                .foregroundStyle(UpDownColor.for_(leaderChange))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .font(DesignTypography.text(size: 9, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let changePercent = board.changePercent {
                Text(Format.percent(changePercent))
                    .font(DesignTypography.number(size: 11, weight: .bold))
                    .foregroundStyle(UpDownColor.for_(changePercent))
                    .frame(width: 72, alignment: .trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 51)
        .background(alignment: .leading) {
            MarketMovementBand(changePercent: board.changePercent)
        }
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(boardAccessibilityLabel))
        .accessibilityValue(Text(boardAccessibilityValue))
    }

    private var boardAccessibilityLabel: String {
        var values = [board.name]
        if let leaderName = board.leaderName {
            values.append("\(String(localized: "领涨")) \(leaderName)")
        }
        return values.joined(separator: ", ")
    }

    private var boardAccessibilityValue: String {
        var values = [String]()
        if let changePercent = board.changePercent {
            values.append(Format.percent(changePercent))
        }
        if let leaderChangePercent = board.leaderChangePercent {
            values.append("\(String(localized: "领涨")) \(Format.percent(leaderChangePercent))")
        }
        return values.joined(separator: ", ")
    }
}

private extension View {
    func marketListRow(_ insets: EdgeInsets = EdgeInsets()) -> some View {
        listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(DesignTokens.bg)
    }
}

private extension RankingType {
    var marketIdentifier: String {
        switch self {
        case .gainers: return "gainers"
        case .losers: return "losers"
        case .changeAmount: return "changeAmount"
        case .volume: return "volume"
        case .amount: return "amount"
        case .turnover: return "turnover"
        case .volumeRatio: return "volumeRatio"
        case .amplitude: return "amplitude"
        }
    }
}

private extension BoardKind {
    var marketIdentifier: String {
        switch self {
        case .industry: return "industry"
        case .concept: return "concept"
        case .region: return "region"
        }
    }
}
