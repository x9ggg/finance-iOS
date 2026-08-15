import Foundation

/// Observable fetch contract for one daily analysis window.
struct RepositoryKlineFetchFacts: Equatable, Sendable {
    var period: KLinePeriod
    var count: Int
    var adjustment: KLineAdjust
    var priceAdjustmentPolicy: PriceAdjustmentPolicy
    var dataSourceKind: DataSourceKind
    var intendedSource: MarketDataSource
    var allowsFallback: Bool
    var repositoryName: String
    var repositoryCacheIdentity: String
    /// The repository boundary retains the typed failure classification so
    /// the analysis Bridge does not have to infer retry semantics from a
    /// localized error string after a fetch has failed.
    var failureClassification: AgentBridgeFailureClassification?
}

enum RepositoryKlineBridgeFailure: Error, Equatable, Sendable, LocalizedError {
    case unsupported(capability: String, provider: String, facts: RepositoryKlineFetchFacts)
    case fetchFailed(message: String, facts: RepositoryKlineFetchFacts)
    case noUsableBars(
        message: String,
        facts: RepositoryKlineFetchFacts,
        issues: [DataQualityIssue],
        mapping: MappedRepositoryKlines
    )

    var errorDescription: String? {
        switch self {
        case .unsupported(let capability, let provider, _):
            return "\(provider) 数据源不提供「\(capability)」数据"
        case .fetchFailed(let message, _), .noUsableBars(let message, _, _, _):
            return message
        }
    }

    var facts: RepositoryKlineFetchFacts {
        switch self {
        case .unsupported(_, _, let facts), .fetchFailed(_, let facts), .noUsableBars(_, let facts, _, _):
            return facts
        }
    }

    var issueCodes: [DataQualityIssueCode] {
        if case .noUsableBars(_, _, let issues, _) = self {
            return issues.map(\.code)
        }
        return []
    }

    var issues: [DataQualityIssue] {
        if case .noUsableBars(_, _, let issues, _) = self {
            return issues
        }
        return []
    }

    var mapping: MappedRepositoryKlines? {
        if case .noUsableBars(_, _, _, let mapping) = self {
            return mapping
        }
        return nil
    }
}

struct AgentKlineQualityDiagnostics: Equatable, Sendable {
    static let minimumModelClosedBarCount = 20
    static let continuationPhrase = "已基于现有数据继续分析"

    var issues: [DataQualityIssue]
    var closedBarCount: Int
    var continuedFromAvailableData: Bool

    static let none = AgentKlineQualityDiagnostics(
        issues: [],
        closedBarCount: 0,
        continuedFromAvailableData: false
    )

    static func clean(closedBarCount: Int) -> AgentKlineQualityDiagnostics {
        AgentKlineQualityDiagnostics(
            issues: [],
            closedBarCount: closedBarCount,
            continuedFromAvailableData: closedBarCount > 0
        )
    }

    var entersModelStages: Bool {
        closedBarCount >= Self.minimumModelClosedBarCount
    }

    var issueCodes: [DataQualityIssueCode] {
        issues.map(\.code)
    }

    var continuationExplanation: String {
        "\(Self.continuationPhrase)（\(closedBarCount) 根已收盘日K）"
    }

    func contains(_ code: DataQualityIssueCode) -> Bool {
        issues.contains { $0.code == code }
    }

    func isBlocking(_ code: DataQualityIssueCode) -> Bool {
        guard contains(code) else { return false }
        return Self.blocksRouting(code, closedBarCount: closedBarCount)
    }

    static func blocksRouting(_ code: DataQualityIssueCode, closedBarCount: Int) -> Bool {
        switch code {
        case .continuityGap, .insufficientClosedBars, .staleData, .unknownCalendarCannotAssertFreshness:
            return false
        case .emptyBars, .outOfOrderTimestamps, .duplicateTimestamps:
            return closedBarCount == 0
        case .nonFiniteOHLC, .invalidOHLCConsistency:
            return closedBarCount == 0
        case .formingBarInSnapshot:
            return false
        }
    }
}

enum RepositoryKlineQualityOutcome: Equatable, Sendable {
    case eligible(
        snapshot: AnalysisSnapshot,
        fetch: RepositoryKlineFetchFacts,
        mapping: MappedRepositoryKlines,
        diagnostics: AgentKlineQualityDiagnostics
    )
    case failed(RepositoryKlineBridgeFailure)

    var issueCodes: [DataQualityIssueCode] {
        switch self {
        case .eligible(_, _, _, let diagnostics):
            return diagnostics.issueCodes
        case .failed(let failure):
            return failure.issueCodes
        }
    }

    var diagnostics: AgentKlineQualityDiagnostics {
        switch self {
        case .eligible(_, _, _, let diagnostics):
            return diagnostics
        case .failed(let failure):
            return AgentKlineQualityDiagnostics(
                issues: failure.issues,
                closedBarCount: 0,
                continuedFromAvailableData: false
            )
        }
    }

    var mapping: MappedRepositoryKlines {
        switch self {
        case .eligible(_, _, let mapping, _):
            return mapping
        case .failed(let failure):
            return failure.mapping ?? MappedRepositoryKlines(
                bars: [],
                rawHighBelowLow: false,
                rawNonFiniteOHLC: false,
                hasFormingHead: false,
                sourceIssues: []
            )
        }
    }

    var fetchFacts: RepositoryKlineFetchFacts? {
        switch self {
        case .eligible(_, let fetch, _, _):
            return fetch
        case .failed(let failure):
            return failure.facts
        }
    }
}

/// Adapts `AppSettings.repository` daily bars into the ported engine and runs `DataQualityGate`.
/// Never calls a model.
enum RepositoryKlineQualityPipeline {
    static func makeFetchFacts(
        security: SecurityID,
        dataSourceKind: DataSourceKind,
        repositoryName: String,
        repositoryCacheIdentity: String
    ) -> Result<RepositoryKlineFetchFacts, RepositoryKlineBridgeFailure> {
        let intendedSource = MarketDataRouting.source(
            for: security.market,
            capability: .chart,
            mode: dataSourceKind
        )
        var facts = RepositoryKlineFetchFacts(
            period: RepositoryKlineMapping.period,
            count: RepositoryKlineMapping.fetchBarCount,
            adjustment: .none,
            priceAdjustmentPolicy: .rawAsTraded,
            dataSourceKind: dataSourceKind,
            intendedSource: intendedSource,
            allowsFallback: dataSourceKind == .automatic,
            repositoryName: repositoryName,
            repositoryCacheIdentity: repositoryCacheIdentity,
            failureClassification: nil
        )

        if !ChartCapabilityMatrix.supportsKLine(
            period: RepositoryKlineMapping.period,
            market: security.market,
            mode: dataSourceKind
        ) {
            return .failure(.unsupported(
                capability: "日K",
                provider: repositoryName,
                facts: facts
            ))
        }

        guard let adjustment = RepositoryKlineMapping.selectAdjustment(
            market: security.market,
            mode: dataSourceKind
        ) else {
            return .failure(.unsupported(
                capability: "日K复权",
                provider: repositoryName,
                facts: facts
            ))
        }

        facts.adjustment = adjustment
        facts.priceAdjustmentPolicy = RepositoryKlineMapping.priceAdjustmentPolicy(for: adjustment)
        return .success(facts)
    }

    static func evaluate(
        bars: [KLineBar],
        security: SecurityID,
        fetch: RepositoryKlineFetchFacts,
        now: Date = Date(),
        calendar: any TradingCalendarProviding = CompositeTradingCalendar()
    ) -> RepositoryKlineQualityOutcome {
        let mapping = RepositoryKlineMapping.mapBars(bars, market: security.market, now: now)
        let series = RepositoryKlineMapping.makeSeries(
            security: security,
            providerID: fetch.repositoryCacheIdentity,
            adjustment: fetch.adjustment
        )
        let gateBars = RepositoryKlineMapping.gateInput(from: mapping)
        let adjustmentEpochUTC = fetch.adjustment == .qfq ? bars.last?.date : nil
        let gated = DataQualityGate.evaluate(
            barsRaw: gateBars,
            series: series,
            trustTier: .unofficial,
            requiredClosedBarCount: RepositoryKlineMapping.requiredClosedBarCount,
            now: now,
            calendar: calendar,
            requestTime: now,
            captureDelaySeconds: nil,
            adjustmentEpochUTC: adjustmentEpochUTC
        )
        let result = supplementHiddenSourceDefects(gated, mapping: mapping)
        return route(result, fetch: fetch, mapping: mapping)
    }

    /// Production fetch: only the passed-in repository. Analysis window is 120 closed bars;
    /// request count is 121 so a forming head can be dropped. Rethrows cancellation only.
    static func fetchAndEvaluate(
        security: SecurityID,
        repository: MarketDataProvider,
        dataSourceKind: DataSourceKind,
        now: Date = Date(),
        calendar: any TradingCalendarProviding = CompositeTradingCalendar()
    ) async throws -> RepositoryKlineQualityOutcome {
        let factsResult = makeFetchFacts(
            security: security,
            dataSourceKind: dataSourceKind,
            repositoryName: repository.name,
            repositoryCacheIdentity: repository.cacheIdentity
        )
        switch factsResult {
        case .failure(let failure):
            return .failed(failure)
        case .success(let facts):
            do {
                let bars = try await repository.kline(
                    for: security,
                    period: facts.period,
                    count: facts.count,
                    adjust: facts.adjustment
                )
                return evaluate(
                    bars: bars,
                    security: security,
                    fetch: facts,
                    now: now,
                    calendar: calendar
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as DataSourceError {
                if case .unsupported(let capability, let provider) = error {
                    return .failed(.unsupported(
                        capability: capability,
                        provider: provider,
                        facts: facts
                    ))
                }
                var failedFacts = facts
                failedFacts.failureClassification = AgentBridgeFailureClassifier.classify(error)
                return .failed(.fetchFailed(message: error.localizedDescription, facts: failedFacts))
            } catch {
                var failedFacts = facts
                failedFacts.failureClassification = AgentBridgeFailureClassifier.classify(error)
                return .failed(.fetchFailed(message: error.localizedDescription, facts: failedFacts))
            }
        }
    }

    private static func route(
        _ result: DataQualityGateResult,
        fetch: RepositoryKlineFetchFacts,
        mapping: MappedRepositoryKlines
    ) -> RepositoryKlineQualityOutcome {
        switch result {
        case .eligible(let snapshot):
            return .eligible(
                snapshot: snapshot,
                fetch: fetch,
                mapping: mapping,
                diagnostics: .clean(closedBarCount: snapshot.closedBars.count)
            )
        case .ineligible(let outcome):
            let usable = usableClosedBars(from: mapping, issues: outcome.issues)
            if usable.isEmpty {
                return .failed(.noUsableBars(
                    message: noUsableMessage(issues: outcome.issues),
                    facts: fetch,
                    issues: outcome.issues,
                    mapping: mapping
                ))
            }
            let window = Array(usable.prefix(RepositoryKlineMapping.requiredClosedBarCount))
            var issues = outcome.issues
            if window.count < RepositoryKlineMapping.requiredClosedBarCount,
               !issues.contains(where: { $0.code == .insufficientClosedBars }) {
                issues.append(DataQualityIssue(
                    code: .insufficientClosedBars,
                    message: "已收盘棒不足：\(window.count) / 需要 \(RepositoryKlineMapping.requiredClosedBarCount)"
                ))
            }
            let snapshot = AnalysisSnapshot(
                series: outcome.series,
                closedBars: window,
                provenance: outcome.provenance,
                k1OpenTimeUTCMs: window[0].tsOpen
            )
            return .eligible(
                snapshot: snapshot,
                fetch: fetch,
                mapping: mapping,
                diagnostics: AgentKlineQualityDiagnostics(
                    issues: issues,
                    closedBarCount: window.count,
                    continuedFromAvailableData: true
                )
            )
        }
    }

    private static func usableClosedBars(
        from mapping: MappedRepositoryKlines,
        issues: [DataQualityIssue]
    ) -> [KlineBar] {
        if issues.contains(where: { $0.code == .emptyBars }) {
            return []
        }
        let closed = RepositoryKlineMapping.gateInput(from: mapping).filter(\.closed)
        var usable: [KlineBar] = []
        usable.reserveCapacity(closed.count)
        for bar in closed {
            let normalized = bar.normalized()
            let values = [normalized.open, normalized.high, normalized.low, normalized.close]
            if values.contains(where: { !$0.isFinite }) { continue }
            if normalized.high < normalized.low { continue }
            usable.append(normalized)
        }
        return usable.enumerated().map { index, bar in
            var next = bar
            next.seq = index + 1
            next.closed = true
            return next
        }
    }

    private static func noUsableMessage(issues: [DataQualityIssue]) -> String {
        if issues.contains(where: { $0.code == .emptyBars }) {
            return "没有可用 K 线"
        }
        if issues.contains(where: { $0.code == .outOfOrderTimestamps }) {
            return "K 线时间戳乱序，没有可用分析序列"
        }
        if issues.contains(where: { $0.code == .duplicateTimestamps }) {
            return "K 线时间戳重复，没有可用分析序列"
        }
        return "净化后没有可用 K 线"
    }

    /// `normalized()` can hide raw `high < low` and some NaN/Inf. Flags are window-scoped.
    private static func supplementHiddenSourceDefects(
        _ result: DataQualityGateResult,
        mapping: MappedRepositoryKlines
    ) -> DataQualityGateResult {
        var extras = mapping.sourceIssues
        if mapping.rawNonFiniteOHLC {
            extras.append(DataQualityIssue(
                code: .nonFiniteOHLC,
                message: "存在非有限 OHLC（NaN/Inf）（净化前）"
            ))
        }
        if mapping.rawHighBelowLow {
            extras.append(DataQualityIssue(
                code: .invalidOHLCConsistency,
                message: "high < low（净化前）"
            ))
        }
        guard !extras.isEmpty else { return result }

        switch result {
        case .eligible(let snapshot):
            return .ineligible(DataQualityNoPlanOutcome(
                series: snapshot.series,
                issues: uniquedIssues(extras),
                chartableBars: mapping.bars,
                provenance: snapshot.provenance
            ))
        case .ineligible(var outcome):
            for extra in extras where !outcome.issues.contains(where: { $0.code == extra.code }) {
                outcome.issues.append(extra)
            }
            return .ineligible(outcome)
        }
    }

    private static func uniquedIssues(_ issues: [DataQualityIssue]) -> [DataQualityIssue] {
        var seen = Set<DataQualityIssueCode>()
        return issues.filter { seen.insert($0.code).inserted }
    }
}
