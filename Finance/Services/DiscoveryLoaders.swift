import Foundation

enum DiscoverySectionState<Value> {
    case idle, loading, ready(Value), failed(Error)
    var value: Value? { if case .ready(let v) = self { return v }; return nil }
    var isLoading: Bool { if case .loading = self { return true }; return false }
    var error: Error? { if case .failed(let e) = self { return e }; return nil }
}

enum MarketIndexCatalog {
    static let aShare: [SecurityID] = [
        SecurityID(market: .sh, code: "000001"),
        SecurityID(market: .sz, code: "399001"),
        SecurityID(market: .sz, code: "399006"),
    ]
    static let hongKong: [SecurityID] = [
        SecurityID(market: .hk, code: "HSI"),
        SecurityID(market: .hk, code: "HSCEI"),
        SecurityID(market: .hk, code: "HSTECH"),
    ]
    static let unitedStates: [SecurityID] = [
        SecurityID(market: .us, code: "DJI"),
        SecurityID(market: .us, code: "IXIC"),
        SecurityID(market: .us, code: "GSPC"),
    ]
    static func indices(for scope: RankingScope) -> [SecurityID] {
        switch scope {
        case .shsz, .sh, .sz: return aShare
        case .hk: return hongKong
        case .us: return unitedStates
        }
    }
    static func providerSymbols(for security: SecurityID) -> (eastmoney: String, tencent: String, yahoo: String, timeZone: TimeZone) {
        (security.emSecID, security.tencentSymbol, security.yahooSymbol, security.market.exchangeTimeZone)
    }
}

@MainActor
final class HomeDiscoveryLoader: ObservableObject {
    @Published private(set) var indices: DiscoverySectionState<[Quote]> = .idle
    @Published private(set) var watchlistSummary: DiscoverySectionState<[Quote]> = .idle
    @Published private(set) var headlines: DiscoverySectionState<[NewsItem]> = .idle
    @Published private(set) var provenanceSource: MarketDataSource?
    private var loadGeneration = 0

    func reload(provider: MarketDataProvider, indexSecurities: [SecurityID] = MarketIndexCatalog.aShare, watchlistSecurities: [SecurityID]) async {
        loadGeneration += 1
        let generation = loadGeneration
        if indices.value == nil { indices = .loading }
        if watchlistSummary.value == nil { watchlistSummary = .loading }
        if headlines.value == nil { headlines = .loading }
        async let a: Void = loadIndices(provider: provider, securities: indexSecurities, generation: generation)
        async let b: Void = loadWatchlist(provider: provider, securities: Array(watchlistSecurities.prefix(6)), generation: generation)
        async let c: Void = loadHeadlines(provider: provider, generation: generation)
        _ = await (a, b, c)
    }

    private func loadIndices(provider: MarketDataProvider, securities: [SecurityID], generation: Int) async {
        do {
            let quotes = try await provider.quotes(for: securities)
            guard generation == loadGeneration else { return }
            indices = .ready(quotes)
            if let source = quotes.first?.observation?.source { provenanceSource = source }
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            if indices.value == nil { indices = .failed(error) }
        }
    }

    private func loadWatchlist(provider: MarketDataProvider, securities: [SecurityID], generation: Int) async {
        guard !securities.isEmpty else {
            guard generation == loadGeneration else { return }
            watchlistSummary = .ready([])
            return
        }
        do {
            let quotes = try await provider.quotes(for: securities)
            guard generation == loadGeneration else { return }
            watchlistSummary = .ready(quotes)
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            if watchlistSummary.value == nil { watchlistSummary = .failed(error) }
        }
    }

    private func loadHeadlines(provider: MarketDataProvider, generation: Int) async {
        do {
            let items = try await provider.news(for: nil, count: 50)
            guard generation == loadGeneration else { return }
            headlines = .ready(items)
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            headlines = .failed(error)
        }
    }
}

@MainActor
final class NewsChannelSession: ObservableObject {
    @Published private(set) var channel: NewsChannel
    @Published private(set) var items: [NewsItem] = []
    @Published private(set) var loadError: Error?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var canLoadMore = true
    @Published private(set) var page = 1
    private var requestID = 0
    private let pageSize: Int

    init(channel: NewsChannel = .headline, pageSize: Int = 30) {
        self.channel = channel
        self.pageSize = pageSize
    }

    func select(channel newChannel: NewsChannel, provider: MarketDataProvider) async {
        guard newChannel != channel || items.isEmpty else { await reload(provider: provider); return }
        channel = newChannel
        items = []
        loadError = nil
        page = 1
        canLoadMore = true
        await reload(provider: provider)
    }

    func reload(provider: MarketDataProvider) async {
        requestID += 1
        let id = requestID
        let target = channel
        isLoading = true
        defer { if id == requestID { isLoading = false } }
        do {
            let result = try await provider.newsFeed(channel: target, count: pageSize)
            guard id == requestID, channel == target else { return }
            items = result
            page = 1
            canLoadMore = result.count >= pageSize
            loadError = nil
        } catch {
            guard id == requestID, channel == target, !Task.isCancelled else { return }
            // Keep previously displayed page when refresh fails so cache/source context remains.
            if items.isEmpty {
                loadError = error
            }
            canLoadMore = !items.isEmpty
        }
    }

    func loadMore(provider: MarketDataProvider) async {
        guard canLoadMore, !isLoading, !isLoadingMore else { return }
        requestID += 1
        let id = requestID
        let target = channel
        let nextPage = page + 1
        let expandedCount = pageSize * nextPage
        isLoadingMore = true
        defer { if id == requestID { isLoadingMore = false } }
        do {
            let expanded = try await provider.newsFeed(channel: target, count: expandedCount)
            guard id == requestID, channel == target else { return }
            if expanded.count <= items.count {
                canLoadMore = false
            } else {
                items = expanded
                page = nextPage
                canLoadMore = expanded.count >= expandedCount
            }
            loadError = nil
        } catch {
            guard id == requestID, channel == target, !Task.isCancelled else { return }
            if items.isEmpty { loadError = error }
            canLoadMore = false
        }
    }

    func applyIfCurrent(channel expected: NewsChannel, requestID expectedID: Int, items newItems: [NewsItem]) {
        guard channel == expected, requestID == expectedID else { return }
        items = newItems
        loadError = nil
    }

    var currentRequestID: Int { requestID }
}
