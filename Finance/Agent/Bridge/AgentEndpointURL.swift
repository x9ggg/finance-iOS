import Foundation

enum AgentEndpointURL: Equatable {
    case accepted(URL)
    case emptyPending
    case rejected(reason: String)

    enum Rejection: Equatable {
        case emptyNotAllowed
        case httpForbidden
        case httpsRequired
        case missingHost
        case notAbsoluteHTTPS

        var reason: String {
            switch self {
            case .emptyNotAllowed: return "基址不能为空"
            case .httpForbidden: return "仅允许 HTTPS，已拒绝 HTTP"
            case .httpsRequired: return "仅允许 HTTPS"
            case .missingHost: return "基址缺少主机名"
            case .notAbsoluteHTTPS: return "基址必须是绝对 HTTPS URL"
            }
        }
    }

    static func validate(_ raw: String, provider: ProviderKind) -> AgentEndpointURL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return allowsEmpty(provider) ? .emptyPending : .rejected(reason: Rejection.emptyNotAllowed.reason)
        }

        guard let url = URL(string: trimmed), url.scheme != nil else {
            return .rejected(reason: Rejection.notAbsoluteHTTPS.reason)
        }
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else {
            return .rejected(reason: Rejection.notAbsoluteHTTPS.reason)
        }
        if scheme == "http" {
            return .rejected(reason: Rejection.httpForbidden.reason)
        }
        guard scheme == "https" else {
            return .rejected(reason: Rejection.httpsRequired.reason)
        }
        guard let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty else {
            return .rejected(reason: Rejection.missingHost.reason)
        }
        return .accepted(url)
    }

    static func allowsEmpty(_ provider: ProviderKind) -> Bool {
        provider == .claude || provider == .generic
    }
}
