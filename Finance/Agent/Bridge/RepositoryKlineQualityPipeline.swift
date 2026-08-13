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
}

enum RepositoryKlineBridgeFailure: Error, Equatable, Sendable, LocalizedError {
    case unsupported(capability: String, provider: String, facts: RepositoryKlineFetchFacts)
    case fetchFailed(message: String, facts: RepositoryKlineFetchFacts)

    var errorDescription: String? {
        switch self {
        case .unsupported(let capability, let provider, _):
            return "\(provider) 数据源不提供「\(capability)」数据"
        case .fetchFailed(let message, _):
            return message
        }
    }

    var facts: RepositoryKlineFetchFacts {
        switch self {
        case .unsupported(_, _, let facts), .fetchFailed(_, let facts):
            return facts
        }
    }
}

enum RepositoryKlineQualityOutcome: Equatable, Sendable {
    case eligible(snapshot: AnalysisSnapshot, fetch: RepositoryKlineFetchFacts, mapping: MappedRepositoryKlines)
    case ineligible(outcome: DataQualityNoPlanOutcome, fetch: RepositoryKlineFetchFacts, mapping: MappedRepositoryKlines)
    case failed(RepositoryKlineBridgeFailure)

    var issueCodes: [DataQualityIssueCode] {
        if case .ineligible(let outcome, _, _) = self {
            return outcome.issues.map(\.code)
        }
        return []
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
            repositoryCacheIdentity: repositoryCacheIdentity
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
        switch result {
        case .eligible(let snapshot):
            return .eligible(snapshot: snapshot, fetch: fetch, mapping: mapping)
        case .ineligible(let outcome):
            return .ineligible(outcome: outcome, fetch: fetch, mapping: mapping)
        }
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
                return .failed(.fetchFailed(message: error.localizedDescription, facts: facts))
            } catch {
                return .failed(.fetchFailed(message: error.localizedDescription, facts: facts))
            }
        }
    }

    /// `normalized()` can hide raw `high < low` and some NaN/Inf. Flags are window-scoped.
    private static func supplementHiddenSourceDefects(
        _ result: DataQualityGateResult,
        mapping: MappedRepositoryKlines
    ) -> DataQualityGateResult {
        var extras: [DataQualityIssue] = []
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
                issues: extras,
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
}
