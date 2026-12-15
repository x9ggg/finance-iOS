import Foundation

enum AgentSnapshotLoadResult: Sendable {
    case eligible(
        snapshot: AnalysisSnapshot,
        closedBarCount: Int,
        diagnostics: AgentKlineQualityDiagnostics
    )
    case failed(AgentAnalysisFailure)

    var diagnostics: AgentKlineQualityDiagnostics {
        switch self {
        case .eligible(_, _, let diagnostics):
            return diagnostics
        case .failed:
            return .none
        }
    }
}

enum AgentSnapshotLoader {
    static func load(
        security: SecurityID,
        repository: MarketDataProvider,
        dataSourceKind: DataSourceKind
    ) async throws -> AgentSnapshotLoadResult {
        let outcome: RepositoryKlineQualityOutcome
#if DEBUG
        if AgentUITestFixtures.isEnabled, let fixture = AgentUITestFixtures.qualityOutcome(for: security) {
            outcome = fixture
        } else {
            outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
                security: security,
                repository: repository,
                dataSourceKind: dataSourceKind
            )
        }
#else
        outcome = try await RepositoryKlineQualityPipeline.fetchAndEvaluate(
            security: security,
            repository: repository,
            dataSourceKind: dataSourceKind
        )
#endif
        switch outcome {
        case .eligible(let snapshot, _, _, let diagnostics):
            return .eligible(
                snapshot: snapshot,
                closedBarCount: snapshot.closedBars.count,
                diagnostics: diagnostics
            )
        case .failed(let failure):
            return .failed(.repository(failure))
        }
    }

    /// Queries latest valid spot prices for post-hoc comparison on historical
    /// trace records. Missing or non-positive prices stay omitted (`nil` / `"--"`),
    /// never substituted with `0`.
    static func latestReferencePrices(
        for securities: [SecurityID],
        repository: MarketDataProvider
    ) async -> [SecurityID: Double] {
        var unique: [SecurityID] = []
        var seen = Set<SecurityID>()
        for security in securities where seen.insert(security).inserted {
            unique.append(security)
        }
        guard !unique.isEmpty,
              let quotes = try? await repository.quotes(for: unique) else {
            return [:]
        }
        var prices: [SecurityID: Double] = [:]
        for quote in quotes {
            if let price = quote.lastPrice, price.isFinite, price > 0 {
                prices[quote.security] = price
            }
        }
        return prices
    }
}

enum AgentOutboundPayloadTechnicalFailure: String, Equatable, Sendable {
    case network
    case decode
    case empty
    case unsupported
    case allSources
    case cancelled
    case unknown
}

enum AgentOutboundPayloadNoSendReason: Equatable, Sendable {
    case insufficientSample
    case technical(AgentOutboundPayloadTechnicalFailure)
}

enum AgentOutboundPayloadEndpointFailure: Equatable, Sendable {
    case missingHTTPSBase
    case invalidBaseURL
}

enum AgentOutboundPayloadPreview: Equatable {
    case willSend(recipient: String, messages: [ChatMessage])
    case willNotSend(recipient: String, reason: AgentOutboundPayloadNoSendReason)
    case endpointRejected(reason: AgentOutboundPayloadEndpointFailure)
}

enum AgentOutboundPayloadBuilder {
    static func preview(
        security: SecurityID,
        repository: MarketDataProvider,
        dataSourceKind: DataSourceKind,
        settings: AgentCoreSettings,
        providerKind: ProviderKind,
        baseURL: String
    ) async throws -> AgentOutboundPayloadPreview {
        switch AgentEndpointURL.validate(baseURL, provider: providerKind) {
        case .emptyPending:
            return .endpointRejected(reason: .missingHTTPSBase)
        case .rejected:
            return .endpointRejected(reason: .invalidBaseURL)
        case .accepted(let url):
            let recipient = url.absoluteString
            let loaded: AgentSnapshotLoadResult
            do {
                loaded = try await AgentSnapshotLoader.load(
                    security: security,
                    repository: repository,
                    dataSourceKind: dataSourceKind
                )
            } catch {
                return .willNotSend(
                    recipient: recipient,
                    reason: .technical(AgentBridgeFailureClassifier.outboundTechnicalFailure(for: error))
                )
            }
            switch loaded {
            case .eligible(let snapshot, let closedBarCount, _):
                if closedBarCount < AgentKlineQualityDiagnostics.minimumModelClosedBarCount {
                    return .willNotSend(
                        recipient: recipient,
                        reason: .insufficientSample
                    )
                }
                let messages = PromptAssembler().buildStage1(
                    frame: snapshot.asKlineFrame(),
                    settings: settings
                )
                return .willSend(recipient: recipient, messages: messages)
            case .failed(let failure):
                return .willNotSend(
                    recipient: recipient,
                    reason: .technical(technicalFailure(for: failure))
                )
            }
        }
    }

    private static func technicalFailure(for failure: AgentAnalysisFailure) -> AgentOutboundPayloadTechnicalFailure {
        if failure.isCancellation { return .cancelled }
        switch failure.reason {
        case .noUsableBars:
            return .empty
        case .unsupportedData:
            return .unsupported
        default:
            break
        }
        switch failure.cause {
        case .repositoryDecode:
            return .decode
        case .repositoryHTTP, .providerTransport:
            return .network
        case .repositoryAllSources:
            return .allSources
        default:
            return .unknown
        }
    }

    static func formattedPayload(_ messages: [ChatMessage]) -> String {
        messages.map { message in
            "[\(message.role)]\n\(message.content)"
        }.joined(separator: "\n\n")
    }
}
