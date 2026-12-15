import Foundation

// MARK: - 三市场快照自动路由

/// 快照路由的窄接口。生产环境由各 `MarketDataProvider` 适配，测试可直接注入闭包，
/// 因而能验证超时、坏响应、熔断和单源快照，而不依赖公网。
struct MarketSnapshotEndpoint: Sendable {
    let source: MarketDataSource
    let supportedMarkets: Set<Market>
    let detail: @Sendable (SecurityID) async throws -> (Quote, OrderBook?)
    let search: @Sendable (String) async throws -> [SearchResult]

    init(
        source: MarketDataSource,
        supportedMarkets: Set<Market>,
        detail: @escaping @Sendable (SecurityID) async throws -> (Quote, OrderBook?),
        search: @escaping @Sendable (String) async throws -> [SearchResult]
    ) {
        self.source = source
        self.supportedMarkets = supportedMarkets
        self.detail = detail
        self.search = search
    }

    init(source: MarketDataSource, provider: MarketDataProvider) {
        self.init(
            source: source,
            supportedMarkets: Set(Market.allCases),
            detail: { try await provider.quoteDetail(for: $0) },
            search: { try await provider.search(keyword: $0) }
        )
    }
}

struct MarketRoutingPolicy: Sendable {
    let attemptTimeout: TimeInterval
    let totalTimeout: TimeInterval
    let circuitFailureThreshold: Int
    let circuitOpenDuration: TimeInterval

    init(
        attemptTimeout: TimeInterval = 2,
        totalTimeout: TimeInterval = 6,
        circuitFailureThreshold: Int = 3,
        circuitOpenDuration: TimeInterval = 30
    ) {
        self.attemptTimeout = attemptTimeout
        self.totalTimeout = totalTimeout
        self.circuitFailureThreshold = max(1, circuitFailureThreshold)
        self.circuitOpenDuration = circuitOpenDuration
    }

    static let production = MarketRoutingPolicy()
    static let testing = MarketRoutingPolicy(
        attemptTimeout: 0.1,
        totalTimeout: 0.3,
        circuitFailureThreshold: 2,
        circuitOpenDuration: 0.2
    )
}

private actor MarketRouteHealth {
    private struct Key: Hashable {
        let source: MarketDataSource
        let market: Market
    }
    private struct State {
        var consecutiveFailures = 0
        var openUntil: Date?
        var latency: TimeInterval = 0
    }
    private var states: [Key: State] = [:]
    private let threshold: Int
    private let openDuration: TimeInterval

    init(threshold: Int, openDuration: TimeInterval) {
        self.threshold = threshold
        self.openDuration = openDuration
    }

    func isAvailable(_ source: MarketDataSource, market: Market, now: Date = Date()) -> Bool {
        guard let openUntil = states[Key(source: source, market: market)]?.openUntil else { return true }
        return openUntil <= now
    }

    func recordSuccess(_ source: MarketDataSource, market: Market, latency: TimeInterval) {
        let key = Key(source: source, market: market)
        var state = states[key] ?? State()
        state.consecutiveFailures = 0
        state.openUntil = nil
        state.latency = state.latency == 0 ? latency : state.latency * 0.7 + latency * 0.3
        states[key] = state
    }

    func recordFailure(_ source: MarketDataSource, market: Market, now: Date = Date()) {
        let key = Key(source: source, market: market)
        var state = states[key] ?? State()
        state.consecutiveFailures += 1
        if state.consecutiveFailures >= threshold {
            state.openUntil = now.addingTimeInterval(openDuration)
        }
        states[key] = state
        if states.count > 16 {
            states = states.filter { $0.value.openUntil.map { $0 > now } ?? true }
        }
    }

    func prioritize(_ sources: [MarketDataSource], market: Market) -> [MarketDataSource] {
        sources.enumerated().sorted { lhs, rhs in
            // 市场默认顺序每级保留 1 秒权重；已测得的 EWMA 延迟只在确实足以
            // 抵消默认优先级时改变顺序，未探测来源不会凭空获得优势。
            let lhsScore = Double(lhs.offset)
                + (states[Key(source: lhs.element, market: market)]?.latency ?? 0)
            let rhsScore = Double(rhs.offset)
                + (states[Key(source: rhs.element, market: market)]?.latency ?? 0)
            return lhsScore < rhsScore
        }.map(\.element)
    }
}

final class MarketSnapshotRouter: Sendable {
    private enum SearchOutcome: Sendable {
        case success([SearchResult])
        case failure(String)
        case cancelled
    }
    private let endpoints: [MarketDataSource: MarketSnapshotEndpoint]
    private let mode: DataSourceKind
    private let policy: MarketRoutingPolicy
    private let health: MarketRouteHealth

    init(
        endpoints: [MarketDataSource: MarketSnapshotEndpoint],
        mode: DataSourceKind,
        policy: MarketRoutingPolicy = .production
    ) {
        self.endpoints = endpoints
        self.mode = mode
        self.policy = policy
        self.health = MarketRouteHealth(
            threshold: policy.circuitFailureThreshold,
            openDuration: policy.circuitOpenDuration
        )
    }

    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        try await withThrowingTaskGroup(of: (Int, Quote?).self) { group in
            for (index, security) in securities.enumerated() {
                group.addTask {
                    do {
                        return (index, try await self.quoteDetail(for: security).0)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        return (index, nil)
                    }
                }
            }
            var ordered = [Quote?](repeating: nil, count: securities.count)
            for try await (index, quote) in group { ordered[index] = quote }
            return ordered.compactMap { $0 }
        }
    }

    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        let started = Date()
        var failures: [String] = []
        var staleCandidate: (Quote, OrderBook?)?
        let baseSources = orderedSources(for: security.market)
        let sources = mode == .automatic
            ? await health.prioritize(baseSources, market: security.market)
            : baseSources
        guard !sources.isEmpty else {
            throw DataSourceError.unsupported(capability: "行情快照", provider: lockedSourceName)
        }
        for source in sources {
            try Task.checkCancellation()
            guard Date().timeIntervalSince(started) < policy.totalTimeout else { break }
            guard let endpoint = endpoints[source] else {
                if mode != .automatic {
                    throw DataSourceError.unsupported(capability: "行情快照", provider: source.displayName)
                }
                continue
            }
            guard endpoint.supportedMarkets.contains(security.market) else {
                if mode != .automatic {
                    throw DataSourceError.unsupported(capability: "\(security.market.displayName)股行情", provider: source.displayName)
                }
                continue
            }
            guard await health.isAvailable(source, market: security.market) else { continue }
            let attemptStart = Date()
            do {
                let result = try await AsyncDeadline.run(seconds: min(
                    policy.attemptTimeout,
                    max(0.01, policy.totalTimeout - Date().timeIntervalSince(started))
                ), provider: source.displayName) {
                    try await endpoint.detail(security)
                }
                try validate(result.0, expected: security, source: source)
                if mode == .automatic,
                   result.0.observation?.freshness == .stale
                    || result.0.observation?.freshness == .unknown {
                    if staleCandidate == nil { staleCandidate = result }
                    continue
                }
                await health.recordSuccess(
                    source,
                    market: security.market,
                    latency: Date().timeIntervalSince(attemptStart)
                )
                return result
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures.append("\(source.displayName): \(error.localizedDescription)")
                await health.recordFailure(source, market: security.market)
                if mode != .automatic { throw error }
            }
        }
        if let staleCandidate { return staleCandidate }
        throw DataSourceError.allSourcesFailed(
            failures.isEmpty ? "候选源暂时熔断或不支持该市场" : failures.joined(separator: "; ")
        )
    }

    func search(keyword: String) async throws -> [SearchResult] {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        let sources = mode == .automatic ? automaticSearchOrder : orderedSources(for: .sh)
        var merged: [SecurityID: SearchResult] = [:]
        var failures: [String] = []
        var successfulSources = 0
        if mode == .automatic {
            await withTaskGroup(of: SearchOutcome.self) { group in
                for source in sources {
                    guard let endpoint = endpoints[source] else { continue }
                    group.addTask {
                        do {
                            return .success(try await AsyncDeadline.run(
                                seconds: self.policy.attemptTimeout,
                                provider: source.displayName
                            ) { try await endpoint.search(term) })
                        } catch is CancellationError {
                            return .cancelled
                        } catch {
                            return .failure("\(source.displayName): \(error.localizedDescription)")
                        }
                    }
                }
                for await outcome in group {
                    switch outcome {
                    case .success(let results):
                        successfulSources += 1
                        for result in results where merged[result.security] == nil {
                            merged[result.security] = result
                        }
                    case .failure(let message):
                        failures.append(message)
                    case .cancelled:
                        break
                    }
                }
            }
            try Task.checkCancellation()
        } else if let source = sources.first, let endpoint = endpoints[source] {
            let results = try await AsyncDeadline.run(
                seconds: policy.attemptTimeout,
                provider: source.displayName
            ) { try await endpoint.search(term) }
            for result in results { merged[result.security] = result }
        } else {
            throw DataSourceError.unsupported(capability: "证券搜索", provider: lockedSourceName)
        }
        // 即使外部搜索主机暂时不可达，明确代码/指数别名仍能进入详情并触发快照路由。
        let looksLikeExplicitSymbol = term == term.uppercased()
            || term.contains(where: { $0.isNumber })
            || term.contains(".")
            || term.hasPrefix("^")
        if merged.isEmpty,
           looksLikeExplicitSymbol,
           let parsed = SecurityID.parse(term),
           merged[parsed] == nil {
            merged[parsed] = SearchResult(
                security: parsed,
                name: parsed.code,
                typeName: parsed.market.displayName
            )
        }
        if merged.isEmpty, successfulSources == 0, !failures.isEmpty {
            throw DataSourceError.allSourcesFailed(failures.joined(separator: "; "))
        }
        return merged.values.sorted {
            if $0.security.market == $1.security.market { return $0.security.code < $1.security.code }
            return $0.security.market.rawValue < $1.security.market.rawValue
        }
    }

    private var automaticSearchOrder: [MarketDataSource] { [.tencent, .yahoo, .eastmoney] }

    private func orderedSources(for market: Market) -> [MarketDataSource] {
        if mode != .automatic {
            switch mode {
            case .tencent: return [.tencent]
            case .yahoo: return [.yahoo]
            case .eastmoney: return [.eastmoney]
            case .automatic: break
            }
        }
        switch market {
        case .us: return [.yahoo, .tencent, .eastmoney]
        case .sh, .sz, .hk: return [.tencent, .yahoo, .eastmoney]
        }
    }

    private var lockedSourceName: String {
        switch mode {
        case .automatic: return "自动路由"
        case .tencent: return MarketDataSource.tencent.displayName
        case .yahoo: return MarketDataSource.yahoo.displayName
        case .eastmoney: return MarketDataSource.eastmoney.displayName
        }
    }

    private func validate(_ quote: Quote, expected: SecurityID, source: MarketDataSource) throws {
        guard quote.security == expected else {
            throw DataSourceError.badResponse("证券标识不匹配")
        }
        guard !quote.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DataSourceError.badResponse("证券名称缺失")
        }
        guard let price = quote.lastPrice, price.isFinite, price > 0 else {
            throw DataSourceError.badResponse("最新价缺失或越界")
        }
        for value in [quote.prevClose, quote.open, quote.high, quote.low].compactMap({ $0 }) {
            guard value.isFinite, value >= 0, value < price * 100 else {
                throw DataSourceError.badResponse("价格字段越界")
            }
        }
        if let high = quote.high, let low = quote.low, high < low {
            throw DataSourceError.badResponse("最高价低于最低价")
        }
        for value in [
            quote.volume, quote.amount, quote.totalMarketCap, quote.floatMarketCap,
        ].compactMap({ $0 }) {
            guard value.isFinite, value >= 0, value <= 1e18 else {
                throw DataSourceError.badResponse("成交量、金额或市值单位越界")
            }
        }
        for value in [
            quote.turnoverRate, quote.peRatio, quote.pbRatio, quote.amplitude, quote.volumeRatio,
        ].compactMap({ $0 }) {
            guard value.isFinite, abs(value) <= 1e6 else {
                throw DataSourceError.badResponse("比率字段越界")
            }
        }
        guard let observation = quote.observation,
              observation.source == source,
              observation.market == expected.market else {
            throw DataSourceError.badResponse("来源声明与路由源不一致")
        }
        guard quote.currencyCode == expected.market.currencyCode else {
            throw DataSourceError.badResponse("币种与市场不匹配")
        }
        guard observation.receivedAt.timeIntervalSinceNow <= 300 else {
            throw DataSourceError.badResponse("接收时间来自未来")
        }
        if let observedAt = observation.observedAt {
            guard observedAt.timeIntervalSinceNow <= 300,
                  observation.receivedAt.timeIntervalSince(observedAt) >= -300,
                  Date().timeIntervalSince(observedAt) <= 7 * 86_400 else {
                throw DataSourceError.badResponse("行情时间无效或过旧")
            }
        }
        let expectedStatus = MarketClock.status(
            for: expected.market,
            at: observation.observedAt ?? observation.receivedAt
        )
        guard observation.marketStatus == expectedStatus else {
            throw DataSourceError.badResponse("交易时段与市场不匹配")
        }
    }

}
