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
}

enum AgentOutboundPayloadNoSendReason: String, Equatable, Sendable {
    case insufficientSample
    case qualityGate

    var localizationKey: String {
        switch self {
        case .insufficientSample:
            return "本次不会发送模型请求 / 样本不足"
        case .qualityGate:
            return "本次不会发送模型请求 / 闸门未过"
        }
    }
}

enum AgentOutboundPayloadPreview: Equatable {
    case willSend(recipient: String, messages: [ChatMessage])
    case willNotSend(recipient: String, reason: AgentOutboundPayloadNoSendReason)
    case endpointRejected(reason: String)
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
            return .endpointRejected(reason: "请先填写 HTTPS 基址")
        case .rejected(let reason):
            return .endpointRejected(reason: reason)
        case .accepted(let url):
            let recipient = url.absoluteString
            switch try await AgentSnapshotLoader.load(
                security: security,
                repository: repository,
                dataSourceKind: dataSourceKind
            ) {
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
            case .failed:
                return .willNotSend(
                    recipient: recipient,
                    reason: .qualityGate
                )
            }
        }
    }

    static func formattedPayload(_ messages: [ChatMessage]) -> String {
        messages.map { message in
            "[\(message.role)]\n\(message.content)"
        }.joined(separator: "\n\n")
    }
}
