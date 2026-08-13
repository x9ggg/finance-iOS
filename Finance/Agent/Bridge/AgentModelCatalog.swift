import Foundation

enum AgentModelCatalog {
    struct State: Equatable {
        var builtIn: [String]
        var remote: [String] = []
        var failureMessage: String?

        var displayed: [String] {
            AgentModelCatalog.merge(suggested: builtIn, remote: remote)
        }
    }

    static func builtIn(for kind: ProviderKind) -> [String] {
        kind.suggestedModels
    }

    static func merge(suggested: [String], remote: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(suggested.count + remote.count)
        for identifier in suggested + remote {
            let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            result.append(trimmed)
        }
        return result
    }

    static func applySuccess(_ state: State, remote: [String]) -> State {
        State(builtIn: state.builtIn, remote: remote, failureMessage: nil)
    }

    static func applyFailure(_ state: State, message: String) -> State {
        State(builtIn: state.builtIn, remote: state.remote, failureMessage: message)
    }

    static func modelsURL(from base: URL) -> URL? {
        var normalized = base.absoluteString
        while normalized.hasSuffix("/") { normalized.removeLast() }
        return URL(string: normalized + "/models")
    }

    static func parseRemoteIDs(from data: Data) throws -> [String] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AgentModelCatalogRefreshError.unparseable
        }
        guard let root = object as? [String: Any], let items = root["data"] as? [Any] else {
            throw AgentModelCatalogRefreshError.unparseable
        }
        var identifiers: [String] = []
        for item in items {
            if let id = item as? String {
                let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { identifiers.append(trimmed) }
                continue
            }
            if let dictionary = item as? [String: Any],
               let id = dictionary["id"] as? String {
                let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { identifiers.append(trimmed) }
            }
        }
        return identifiers
    }
}

enum AgentModelCatalogRefreshError: Error, Equatable {
    case missingKey
    case unparseable
    case httpStatus(Int)
    case network

    var message: String {
        switch self {
        case .missingKey: return "未设置 API Key"
        case .unparseable: return "刷新失败：响应无法解析"
        case .httpStatus(401), .httpStatus(403): return "刷新失败：鉴权失败"
        case .httpStatus(let status): return "刷新失败：HTTP \(status)"
        case .network: return "刷新失败：网络错误"
        }
    }
}

enum AgentModelCatalogRefresh {
    static func perform(url: URL, provider: ProviderKind) async -> Result<[String], AgentModelCatalogRefreshError> {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            try AgentCredentialStore.authorize(&request, for: provider)
        } catch {
            return .failure(.missingKey)
        }

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(.network)
            }
            guard (200...299).contains(http.statusCode) else {
                return .failure(.httpStatus(http.statusCode))
            }
            do {
                return .success(try AgentModelCatalog.parseRemoteIDs(from: data))
            } catch {
                return .failure(.unparseable)
            }
        } catch {
            return .failure(.network)
        }
    }
}
