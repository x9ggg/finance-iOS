import Foundation

/// Raw failures classified at the Bridge boundary. Diagnostics are retained
/// for traces only; Views consume the typed disposition and provenance below.
enum AgentBridgeFailureClassification: Sendable, Equatable {
    case cancelled
    case contract(diagnostic: String)
    case http(status: Int, diagnostic: String)
    case quota(diagnostic: String)
    case badURL(diagnostic: String)
    case transport(diagnostic: String)
    case timeout(diagnostic: String)
    case tokenBudget(diagnostic: String)
    case allSources(diagnostic: String)
    case unexpected(diagnostic: String)

    var diagnostic: String {
        switch self {
        case .cancelled:
            return "cancelled"
        case .contract(let diagnostic), .http(_, let diagnostic), .quota(let diagnostic),
             .badURL(let diagnostic), .transport(let diagnostic), .timeout(let diagnostic),
             .tokenBudget(let diagnostic), .allSources(let diagnostic),
             .unexpected(let diagnostic):
            return diagnostic
        }
    }
}

/// Typed provenance used by the two presentation adapters. Model contract and
/// HTTP failures are deliberately distinct from Repository decode and HTTP
/// failures even when they share the same transport representation.
enum AgentBridgeFailureCause: Sendable, Equatable {
    case modelContractOutput
    case repositoryDecode
    case modelHTTP(status: Int)
    case repositoryHTTP(status: Int)
    case providerTransport
    case providerFailure
    case repositoryLoad
    case repositoryAllSources

}

extension AgentBridgeFailureClassification {
    var modelCause: AgentBridgeFailureCause? {
        switch self {
        case .contract:
            return .modelContractOutput
        case .http(let status, _):
            return .modelHTTP(status: status)
        case .transport, .timeout:
            return .providerTransport
        case .unexpected:
            return .providerFailure
        case .allSources:
            return .providerFailure
        case .cancelled, .quota, .badURL, .tokenBudget:
            return nil
        }
    }

    var repositoryCause: AgentBridgeFailureCause? {
        switch self {
        case .contract:
            return .repositoryDecode
        case .http(let status, _):
            return .repositoryHTTP(status: status)
        case .transport, .timeout:
            return .providerTransport
        case .allSources:
            return .repositoryAllSources
        case .unexpected:
            return .repositoryLoad
        case .cancelled, .quota, .badURL, .tokenBudget:
            return nil
        }
    }

    /// Model-boundary default retained for callers that only have a raw
    /// classification. Repository adapters use `repositoryCause` explicitly.
    var cause: AgentBridgeFailureCause? { modelCause }
}

enum AgentBridgeNetworkFailureReason: Sendable, Equatable {
    case unavailable
    case timedOut
}

/// Canonical recovery disposition shared by base analysis and follow-up.
enum AgentBridgeFailureDisposition: Sendable, Equatable {
    case cancelled
    case contract
    case authentication
    case configuration
    case network(AgentBridgeNetworkFailureReason)
    case quota
    case tokenBudget
    case unrecoverable
}

enum AgentBridgeFailureClassifier {
    static func classify(_ error: Error) -> AgentBridgeFailureClassification {
        if error is CancellationError { return .cancelled }
        if let source = error as? DataSourceError {
            return classify(dataSourceError: source)
        }
        if error is DecodingError {
            return .contract(diagnostic: error.localizedDescription)
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return .timeout(diagnostic: urlError.localizedDescription)
            case .cancelled:
                return .cancelled
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
                 .resourceUnavailable, .secureConnectionFailed, .cannotLoadFromNetwork:
                return .transport(diagnostic: urlError.localizedDescription)
            default:
                break
            }
        }
        if let error = error as? LLMError {
            switch error {
            case .cancelled:
                return .cancelled
            case .http(let status, let body):
                if status == 402 || isQuotaExhaustedText(body) {
                    return .quota(diagnostic: error.errorDescription ?? body)
                }
                return .http(
                    status: status,
                    diagnostic: error.errorDescription ?? "HTTP \(status)"
                )
            case .quotaExhausted(let message):
                return .quota(diagnostic: error.errorDescription ?? message)
            case .badURL(let message):
                return .badURL(diagnostic: error.errorDescription ?? message)
            case .transport(let message):
                return .transport(diagnostic: error.errorDescription ?? message)
            case .trackingTokenBudgetInsufficient(let message):
                return .tokenBudget(diagnostic: error.errorDescription ?? message)
            }
        }
        return classify(message: error.localizedDescription)
    }

    static func classify(dataSourceError error: DataSourceError) -> AgentBridgeFailureClassification {
        switch error {
        case .unsupported:
            return .unexpected(diagnostic: error.localizedDescription)
        case .network(let underlying):
            let underlyingClassification = classify(underlying)
            switch underlyingClassification {
            case .cancelled:
                return .cancelled
            case .timeout:
                return underlyingClassification
            default:
                return .transport(diagnostic: error.localizedDescription)
            }
        case .timeout:
            return .timeout(diagnostic: error.localizedDescription)
        case .badResponse(let message):
            // A Repository response is a decode/parse boundary unless it
            // carries an explicit HTTP status.
            let payload = message.hasPrefix("数据解析失败:")
                ? String(message.dropFirst("数据解析失败:".count)).trimmingCharacters(in: .whitespaces)
                : message
            if let status = httpStatus(in: payload) {
                return .http(status: status, diagnostic: error.localizedDescription)
            }
            return .contract(diagnostic: error.localizedDescription)
        case .allSourcesFailed:
            return .allSources(diagnostic: "all_sources_failed")
        }
    }

    static func classify(message: String) -> AgentBridgeFailureClassification {
        if let status = httpStatus(in: message) {
            if status == 402 || isQuotaExhaustedText(message) {
                return .quota(diagnostic: message)
            }
            return .http(status: status, diagnostic: message)
        }
        if message.hasPrefix("无效的 base_url：") || message.hasPrefix("无效的 base_url:") {
            return .badURL(diagnostic: message)
        }
        if message == "API 额度耗尽，请充值或更换 API" || message.hasPrefix("额度耗尽：") {
            return .quota(diagnostic: message)
        }
        if message.hasPrefix("网络错误：") {
            return .transport(diagnostic: message)
        }
        if message == "正文中未找到 JSON 对象（以 { 开头）。"
            || message == "JSON 语法错误或被截断，修复后仍无法解析。"
            || message == "归一化后不是 JSON 对象。"
            || message.hasPrefix("缺少必填字段：")
            || message.hasPrefix("字段值/一致性错误：") {
            return .contract(diagnostic: message)
        }
        if message.hasPrefix("本次运行 token 预算不足") {
            return .tokenBudget(diagnostic: message)
        }
        return .unexpected(diagnostic: message)
    }

    static func disposition(
        for classification: AgentBridgeFailureClassification
    ) -> AgentBridgeFailureDisposition {
        switch classification {
        case .cancelled:
            return .cancelled
        case .contract:
            return .contract
        case .http(let status, _):
            switch status {
            case 401, 403:
                return .authentication
            case 404:
                return .configuration
            case 408:
                return .network(.timedOut)
            case 429, 500...599:
                return .network(.unavailable)
            default:
                return .unrecoverable
            }
        case .quota:
            return .quota
        case .badURL:
            return .configuration
        case .transport:
            return .network(.unavailable)
        case .timeout:
            return .network(.timedOut)
        case .tokenBudget:
            return .tokenBudget
        case .allSources, .unexpected:
            return .unrecoverable
        }
    }

    private static func httpStatus(in message: String) -> Int? {
        let prefix = Array(message.utf8.prefix(5))
        guard prefix == Array("HTTP ".utf8) else { return nil }
        let digits = message.utf8.dropFirst(5).prefix { byte in
            byte >= 48 && byte <= 57
        }
        guard !digits.isEmpty else { return nil }
        return Int(String(decoding: digits, as: UTF8.self))
    }
}
