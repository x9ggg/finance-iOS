import Foundation
import Network
import os

private final class ConnectivityStatus: Sendable {
    static let shared = ConnectivityStatus()
    private let monitor = NWPathMonitor()
    private let available = OSAllocatedUnfairLock(initialState: true)

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.available.withLock { $0 = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "com.nineofour.finance.connectivity"))
    }

    var isOffline: Bool { available.withLock { !$0 } }
}

private struct ResponseCacheKey: Hashable {
    let providerID: String
    let capability: String
    let parameters: [String]

    /// 长度前缀编码只用于 SwiftData 元数据和 actor 字典边界，参数中的分隔符
    /// 不会产生碰撞；内存语义仍由结构化字段定义。
    var storageKey: String {
        ([providerID, capability] + parameters)
            .map { "\($0.utf8.count):\($0)" }
            .joined()
    }
}

// MARK: - 响应缓存（TTL + 并发请求合并）

/// 数据层内存缓存。
/// - 相同请求在 TTL 内直接返回缓存，避免页面切换时重复拉取；
/// - 并发的相同请求会合并为一次网络访问（如首页与行情页同时请求指数行情）。
actor ResponseCache {
    static let shared = ResponseCache()

    private struct Entry {
        let expires: Date
        let value: any Sendable
    }

    private struct Inflight {
        let id: UUID
        let task: Task<any Sendable, Error>
        var waiters: Set<UUID>
        let isBackgroundRefresh: Bool
    }

    private var entries: [String: Entry] = [:]
    private var inflight: [String: Inflight] = [:]
    private var failures: [String: Entry] = [:]
    private var failureCounts: [String: Int] = [:]
    private let reportsOffline: @Sendable () -> Bool

    init(reportsOffline: @escaping @Sendable () -> Bool = { ConnectivityStatus.shared.isOffline }) {
        self.reportsOffline = reportsOffline
    }

    /// 失败负缓存时长：不可达的请求在此期间直接抛缓存错误，
    /// 避免自动刷新/手动重试反复撞超时（每次都要白等数秒）。
    private static let baseFailureTTL: TimeInterval = 5

    /// 缓存容量上限：超过后先清过期项，仍超则按过期时间淘汰最早的一批，
    /// 防止长时间浏览大量个股/周期后内存无界增长。
    private static let maxEntries = 256

    private func evictIfNeeded() {
        let now = Date()
        if entries.count > Self.maxEntries {
            entries = entries.filter { $0.value.expires > now }
            let sorted = entries.sorted { $0.value.expires < $1.value.expires }
            for (key, _) in sorted.prefix(entries.count - Self.maxEntries) {
                entries.removeValue(forKey: key)
            }
        }
        failures = failures.filter { $0.value.expires > now }
        if failures.count > Self.maxEntries {
            let sorted = failures.sorted { $0.value.expires < $1.value.expires }
            for (key, _) in sorted.prefix(failures.count - Self.maxEntries) {
                failures.removeValue(forKey: key)
            }
        }
        failureCounts = failureCounts.filter { failures[$0.key] != nil }
    }

    private func recordFailure(_ error: Error, for key: String) {
        let now = Date()
        if let current = failures[key], current.expires > now { return }
        let count = min((failureCounts[key] ?? 0) + 1, 4)
        failureCounts[key] = count
        let ttl = Self.baseFailureTTL * pow(2, Double(count - 1))
        failures[key] = Entry(expires: now.addingTimeInterval(ttl), value: error)
        let category = DiagnosticErrorCategory.categorize(error)
        Task {
            await DiagnosticEventStore.shared.record(provider: "cache", category: category)
        }
        evictIfNeeded()
    }

    private func publishMetadata(
        key: String,
        provider: MarketDataSource,
        storedAt: Date,
        expiresAt: Date
    ) {
        let event = CacheMetadataEvent(
            key: key,
            provider: provider,
            storedAt: storedAt,
            expiresAt: expiresAt
        )
        Task { @MainActor in
            CacheMetadataBus.shared.post(event)
        }
    }

    func fetch<T: Sendable>(
        _ key: String,
        ttl: TimeInterval,
        metadataSource: @escaping @Sendable (T) -> MarketDataSource = { _ in .unknown },
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        if let entry = entries[key], entry.expires > Date(), let value = entry.value as? T {
            return value
        }
        if let failed = failures[key], failed.expires > Date(), let error = failed.value as? Error {
            throw error
        }
        // 已有同 key 请求在途：等它的结果
        if let running = inflight[key] {
            let waiterID = UUID()
            var updated = running
            updated.waiters.insert(waiterID)
            inflight[key] = updated
            do {
                return try await waitForSharedTask(
                    key: key,
                    taskID: running.id,
                    waiterID: waiterID,
                    task: running.task
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Actor 在 await 期间可重入，等待方可能先于最初调用方恢复；
                // 由任一等待方立即登记同一失败，杜绝这个窗口内的重复请求。
                recordFailure(error, for: key)
                throw error
            }
        }
        let taskID = UUID()
        let waiterID = UUID()
        let task = Task<any Sendable, Error> { try await operation() }
        inflight[key] = Inflight(
            id: taskID,
            task: task,
            waiters: [waiterID],
            isBackgroundRefresh: false
        )
        // 只清掉自己注册的在途任务，避免误删后来者刚注册的合并入口
        defer {
            if inflight[key]?.id == taskID { inflight[key] = nil }
        }
        do {
            let value: T = try await waitForSharedTask(
                key: key,
                taskID: taskID,
                waiterID: waiterID,
                task: task
            )
            let storedAt = Date()
            let expiresAt = storedAt.addingTimeInterval(ttl)
            entries[key] = Entry(expires: expiresAt, value: value)
            failures[key] = nil
            failureCounts[key] = nil
            publishMetadata(
                key: key,
                provider: metadataSource(value),
                storedAt: storedAt,
                expiresAt: expiresAt
            )
            evictIfNeeded()
            // 内部 Task 是共享的（请求合并），不能因单个等待方取消而中止；
            // 但等待方自身被取消时（如 .task(id:) 切换）不应把结果交还给过期的调用方
            try Task.checkCancellation()
            return value
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            recordFailure(error, for: key)
            throw error
        }
    }

    private func waitForSharedTask<T: Sendable>(
        key: String,
        taskID: UUID,
        waiterID: UUID,
        task: Task<any Sendable, Error>
    ) async throws -> T {
        defer { releaseWaiter(key: key, taskID: taskID, waiterID: waiterID, cancelled: false) }
        return try await withTaskCancellationHandler {
            guard let value = try await task.value as? T else {
                throw DataSourceError.badResponse("缓存类型不匹配")
            }
            try Task.checkCancellation()
            return value
        } onCancel: {
            Task {
                await self.releaseWaiter(
                    key: key,
                    taskID: taskID,
                    waiterID: waiterID,
                    cancelled: true
                )
            }
        }
    }

    private func releaseWaiter(
        key: String,
        taskID: UUID,
        waiterID: UUID,
        cancelled: Bool
    ) {
        guard var running = inflight[key], running.id == taskID else { return }
        running.waiters.remove(waiterID)
        if cancelled, running.waiters.isEmpty, !running.isBackgroundRefresh {
            running.task.cancel()
        }
        inflight[key] = running
    }

    /// 过期但仍在容忍窗口内时立即返回带标记的旧值，并在后台刷新。
    /// 页面不需要等待不稳定公网；后台失败会进入负缓存，但不会销毁最后可信值。
    func fetchStaleWhileRevalidate<T: Sendable>(
        _ key: String,
        ttl: TimeInterval,
        maxStale: TimeInterval,
        metadataSource: @escaping @Sendable (T) -> MarketDataSource = { _ in .unknown },
        operation: @escaping @Sendable () async throws -> T,
        markStale: @escaping @Sendable (T, Bool) -> T
    ) async throws -> T {
        let now = Date()
        if let entry = entries[key], entry.expires > now, let value = entry.value as? T {
            return value
        }
        if let entry = entries[key],
           entry.expires.addingTimeInterval(maxStale) > now,
           let stale = entry.value as? T {
            let failureActive = (failures[key]?.expires ?? .distantPast) > now
            let offline = reportsOffline() || failureActive
            if inflight[key] == nil, !failureActive {
                beginBackgroundRefresh(
                    key: key,
                    ttl: ttl,
                    metadataSource: metadataSource,
                    operation: operation
                )
            }
            return markStale(stale, offline)
        }
        return try await fetch(
            key,
            ttl: ttl,
            metadataSource: metadataSource,
            operation: operation
        )
    }

    private func beginBackgroundRefresh<T: Sendable>(
        key: String,
        ttl: TimeInterval,
        metadataSource: @escaping @Sendable (T) -> MarketDataSource,
        operation: @escaping @Sendable () async throws -> T
    ) {
        let taskID = UUID()
        let task = Task<any Sendable, Error> { try await operation() }
        inflight[key] = Inflight(
            id: taskID,
            task: task,
            waiters: [],
            isBackgroundRefresh: true
        )
        Task {
            do {
                let value = try await task.value
                guard inflight[key]?.id == taskID else { return }
                let storedAt = Date()
                let expiresAt = storedAt.addingTimeInterval(ttl)
                entries[key] = Entry(expires: expiresAt, value: value)
                failures[key] = nil
                failureCounts[key] = nil
                publishMetadata(
                    key: key,
                    provider: metadataSource(value as! T),
                    storedAt: storedAt,
                    expiresAt: expiresAt
                )
                inflight[key] = nil
                evictIfNeeded()
            } catch is CancellationError {
                if inflight[key]?.id == taskID { inflight[key] = nil }
            } catch {
                guard inflight[key]?.id == taskID else { return }
                recordFailure(error, for: key)
                inflight[key] = nil
                evictIfNeeded()
            }
        }
    }


    func diagnosticCounts() -> (entries: Int, failures: Int, failureCounts: Int) {
        (entries.count, failures.count, failureCounts.count)
    }


    /// 用户触发的缓存清理：移除命中缓存、失败负缓存与退避计数。
    func clearAll() {
        entries.removeAll(keepingCapacity: false)
        failures.removeAll(keepingCapacity: false)
        failureCounts.removeAll(keepingCapacity: false)
    }
}

// MARK: - 带缓存的数据源包装

/// 给任意 MarketDataProvider 加缓存。TTL 按数据的变化频率区分：
/// 行情快照/逐笔 5s、分时 15s、排行 15s、板块 30s、K线 60~300s、
/// 资讯/搜索 5min、F10/新股 1h。
struct CachedDataProvider: MarketDataProvider {
    let base: MarketDataProvider

    var name: String { base.name }
    var cacheIdentity: String { base.cacheIdentity }

    private func key(_ parts: [String]) -> String {
        let capability = parts.first ?? "unknown"
        return ResponseCacheKey(
            providerID: base.cacheIdentity,
            capability: capability,
            parameters: Array(parts.dropFirst())
        ).storageKey
    }

    func quotes(for securities: [SecurityID]) async throws -> [Quote] {
        let ids = securities.map { $0.id }.joined(separator: ",")
        return try await ResponseCache.shared.fetchStaleWhileRevalidate(
            key(["quotes", ids]),
            ttl: 5,
            maxStale: 86_400,
            metadataSource: { $0.first?.observation?.source ?? .unknown },
            operation: { try await base.quotes(for: securities) },
            markStale: { quotes, offline in quotes.map { $0.markedAsCache(offline: offline) } }
        )
    }

    func quoteDetail(for security: SecurityID) async throws -> (Quote, OrderBook?) {
        try await ResponseCache.shared.fetchStaleWhileRevalidate(
            key(["detail", security.id]),
            ttl: 5,
            maxStale: 86_400,
            metadataSource: { $0.0.observation?.source ?? .unknown },
            operation: { try await base.quoteDetail(for: security) },
            markStale: { value, offline in (value.0.markedAsCache(offline: offline), value.1) }
        )
    }

    func minuteChart(for security: SecurityID, days: Int) async throws -> MinuteChart {
        try await ResponseCache.shared.fetch(key(["minute", security.id, String(days)]), ttl: 15) {
            try await base.minuteChart(for: security, days: days)
        }
    }

    func kline(for security: SecurityID, period: KLinePeriod, count: Int, adjust: KLineAdjust) async throws -> [KLineBar] {
        // 日/周/月线盘中基本不变，缓存久一些；分钟线短一些
        let ttl: TimeInterval
        switch period {
        case .day, .week, .month: ttl = 300
        default: ttl = 60
        }
        return try await ResponseCache.shared.fetch(key(["kline", security.id, period.rawValue, String(count), adjust.rawValue]), ttl: ttl) {
            try await base.kline(for: security, period: period, count: count, adjust: adjust)
        }
    }

    func tickTrades(for security: SecurityID) async throws -> [TickTrade] {
        try await ResponseCache.shared.fetch(key(["ticks", security.id]), ttl: 5) {
            try await base.tickTrades(for: security)
        }
    }

    func ranking(type: RankingType, scope: RankingScope, count: Int) async throws -> [Quote] {
        try await ResponseCache.shared.fetch(key(["ranking", type.rawValue, scope.rawValue, String(count)]), ttl: 15) {
            try await base.ranking(type: type, scope: scope, count: count)
        }
    }

    func boards(kind: BoardKind) async throws -> [BoardItem] {
        try await ResponseCache.shared.fetch(key(["boards", kind.rawValue]), ttl: 30) {
            try await base.boards(kind: kind)
        }
    }

    func boardStocks(boardCode: String, count: Int) async throws -> [Quote] {
        try await ResponseCache.shared.fetch(key(["boardStocks", boardCode, String(count)]), ttl: 15) {
            try await base.boardStocks(boardCode: boardCode, count: count)
        }
    }

    func search(keyword: String) async throws -> [SearchResult] {
        try await ResponseCache.shared.fetch(key(["search", keyword]), ttl: 600) {
            try await base.search(keyword: keyword)
        }
    }

    func news(for security: SecurityID?, count: Int) async throws -> [NewsItem] {
        try await ResponseCache.shared.fetch(key(["news", security?.id ?? "global", String(count)]), ttl: 300) {
            try await base.news(for: security, count: count)
        }
    }

    func profile(for security: SecurityID) async throws -> StockProfile {
        try await ResponseCache.shared.fetch(key(["profile", security.id]), ttl: 3600) {
            try await base.profile(for: security)
        }
    }

    func ipoCalendar() async throws -> [IPOItem] {
        try await ResponseCache.shared.fetch(key(["ipo"]), ttl: 3600) {
            try await base.ipoCalendar()
        }
    }

    func stockPool(kind: StockPoolKind) async throws -> [LimitUpItem] {
        try await ResponseCache.shared.fetch(key(["pool", kind.rawValue]), ttl: 60) {
            try await base.stockPool(kind: kind)
        }
    }

    // MARK: 扩展能力转发（必须显式转发，否则会落到协议默认的 unsupported 实现）

    func marketBreadth() async throws -> MarketBreadth {
        try await ResponseCache.shared.fetch(key(["breadth"]), ttl: 30) {
            try await base.marketBreadth()
        }
    }

    func fundFlow(for security: SecurityID) async throws -> FundFlowToday {
        try await ResponseCache.shared.fetch(key(["fflow", security.id]), ttl: 30) {
            try await base.fundFlow(for: security)
        }
    }

    func fundFlowRanking(count: Int) async throws -> [FundFlowRankItem] {
        try await ResponseCache.shared.fetch(key(["fflowRank", String(count)]), ttl: 30) {
            try await base.fundFlowRanking(count: count)
        }
    }

    func dragonTiger(count: Int) async throws -> [DragonTigerItem] {
        try await ResponseCache.shared.fetch(key(["lhb", String(count)]), ttl: 600) {
            try await base.dragonTiger(count: count)
        }
    }

    func topHolders(for security: SecurityID) async throws -> [HolderItem] {
        try await ResponseCache.shared.fetch(key(["holders", security.id]), ttl: 3600) {
            try await base.topHolders(for: security)
        }
    }

    func dividends(for security: SecurityID) async throws -> [DividendItem] {
        try await ResponseCache.shared.fetch(key(["dividends", security.id]), ttl: 3600) {
            try await base.dividends(for: security)
        }
    }

    func financialHistory(for security: SecurityID) async throws -> [FinancialPeriodItem] {
        try await ResponseCache.shared.fetch(key(["finHistory", security.id]), ttl: 3600) {
            try await base.financialHistory(for: security)
        }
    }

    func convertibleBonds(count: Int) async throws -> [ConvertibleBond] {
        try await ResponseCache.shared.fetch(key(["cbonds", String(count)]), ttl: 300) {
            try await base.convertibleBonds(count: count)
        }
    }

    func ahComparison(count: Int) async throws -> [AHPair] {
        try await ResponseCache.shared.fetch(key(["ah", String(count)]), ttl: 60) {
            try await base.ahComparison(count: count)
        }
    }

    func newsFeed(channel: NewsChannel, count: Int) async throws -> [NewsItem] {
        try await ResponseCache.shared.fetch(key(["newsFeed", channel.rawValue, String(count)]), ttl: 120) {
            try await base.newsFeed(channel: channel, count: count)
        }
    }

    func hsgtSummary() async throws -> HSGTSummary {
        try await ResponseCache.shared.fetch(key(["hsgt"]), ttl: 60) {
            try await base.hsgtSummary()
        }
    }
}

private enum ResponseCacheTTL {
    /// Intraday shapes change more slowly than quote snapshots. Keeping this tier
    /// separate prevents a price refresh from refetching every visible sparkline.
    static let sparkline: TimeInterval = 120
}

extension MarketDataProvider {
    /// Reusable slow-refresh track for compact intraday charts. This deliberately
    /// keeps the provider protocol unchanged: pages still request the existing
    /// real `MinuteChart` contract through their Repository boundary.
    func sparklineChart(for security: SecurityID) async throws -> MinuteChart {
        let cacheKey = ResponseCacheKey(
            providerID: cacheIdentity,
            capability: "sparkline",
            parameters: [security.id, "1"]
        ).storageKey
        return try await ResponseCache.shared.fetch(cacheKey, ttl: ResponseCacheTTL.sparkline) {
            try await minuteChart(for: security, days: 1)
        }
    }
}

// MARK: - 预加载

enum Preloader {
    /// 沪深主要指数（首页、行情页、预加载共用同一列表，保证命中同一缓存 key）
    static let mainIndices = MarketIndexCatalog.aShare

    /// App 启动后并发预热常用数据：指数、自选行情、要闻、涨幅榜、行业板块。
    /// 全部写入 ResponseCache，各 Tab 首次打开即秒出。失败静默（页面自己会重试）。
    static func warmUp(provider: MarketDataProvider, watchlist: [SecurityID]) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = try? await provider.quotes(for: mainIndices) }
            group.addTask { _ = try? await provider.quotes(for: watchlist) }
            group.addTask { _ = try? await provider.news(for: nil, count: 50) }
            group.addTask { _ = try? await provider.ranking(type: .gainers, scope: .shsz, count: 30) }
            group.addTask { _ = try? await provider.boards(kind: .industry) }
        }
    }
}
