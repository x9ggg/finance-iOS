import Foundation

enum AgentConnectionTestOutcome: Equatable, Error {
    case success
    case authenticationFailure
    case networkFailure
    case serverFailure(status: Int)
    case invalidEndpoint(reason: String)
    case emptyDraft

    var message: String {
        switch self {
        case .success:
            return "连接成功"
        case .authenticationFailure:
            return "测试连接失败：鉴权失败"
        case .networkFailure:
            return "测试连接失败：网络错误"
        case .serverFailure(let status):
            return "测试连接失败：HTTP \(status)"
        case .invalidEndpoint(let reason):
            return reason
        case .emptyDraft:
            return "请先输入 API Key"
        }
    }

    var statusIdentifier: String {
        switch self {
        case .success:
            return "success"
        case .authenticationFailure:
            return "authentication"
        case .networkFailure:
            return "network"
        case .serverFailure:
            return "server"
        case .invalidEndpoint:
            return "endpoint"
        case .emptyDraft:
            return "empty-draft"
        }
    }
}

enum AgentConnectionTestPresentation: Equatable {
    case idle
    case inProgress
    case finished(AgentConnectionTestOutcome)

    var message: String? {
        switch self {
        case .idle:
            return nil
        case .inProgress:
            return "测试中"
        case .finished(let outcome):
            return outcome.message
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .inProgress:
            return "settings.status.smart-analysis.api-key.test.in-progress"
        case .idle, .finished:
            return "settings.status.smart-analysis.api-key.test"
        }
    }

    var accessibilityValue: String {
        switch self {
        case .idle:
            return ""
        case .inProgress:
            return "in-progress"
        case .finished(let outcome):
            return outcome.statusIdentifier
        }
    }
}

enum AgentAPIKeyDraft {
    static func canSave(_ draft: String, isTesting: Bool = false) -> Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isTesting
    }
}

enum AgentConnectionTestClassifier {
    static func classify(httpStatus: Int) -> AgentConnectionTestOutcome {
        switch httpStatus {
        case 200...299:
            return .success
        case 401, 403:
            return .authenticationFailure
        default:
            return .serverFailure(status: httpStatus)
        }
    }

    static func classify(response: URLResponse?, error: Error?) -> AgentConnectionTestOutcome {
        if error != nil {
            return .networkFailure
        }
        guard let http = response as? HTTPURLResponse else {
            return .networkFailure
        }
        return classify(httpStatus: http.statusCode)
    }
}

struct AgentConnectionTestPreparedRequest: Equatable {
    var url: URL
    var token: String
}

enum AgentConnectionTestRequest {
    static func prepare(
        draft: String,
        baseURL: String,
        provider: ProviderKind
    ) -> Result<AgentConnectionTestPreparedRequest, AgentConnectionTestOutcome> {
        let token = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return .failure(.emptyDraft) }

        switch AgentEndpointURL.validate(baseURL, provider: provider) {
        case .emptyPending:
            return .failure(.invalidEndpoint(reason: "请先填写 HTTPS 基址"))
        case .rejected(let reason):
            return .failure(.invalidEndpoint(reason: reason))
        case .accepted(let base):
            guard let url = AgentModelCatalog.modelsURL(from: base) else {
                return .failure(.invalidEndpoint(reason: AgentEndpointURL.Rejection.notAbsoluteHTTPS.reason))
            }
            return .success(AgentConnectionTestPreparedRequest(url: url, token: token))
        }
    }
}

enum AgentConnectionTester {
    static func perform(_ prepared: AgentConnectionTestPreparedRequest) async -> AgentConnectionTestOutcome {
        var request = URLRequest(url: prepared.url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(prepared.token)", forHTTPHeaderField: "Authorization")

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(for: request)
            return AgentConnectionTestClassifier.classify(response: response, error: nil)
        } catch {
            return AgentConnectionTestClassifier.classify(response: nil, error: error)
        }
    }
}
