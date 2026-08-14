import Foundation

struct AgentAuthorizedStreamingClient: LLMStreamingClient, Sendable {
    let providerKind: ProviderKind

    func streamChat(
        messages: [ChatMessage],
        provider: ProviderSettings,
        cancel: CancelToken,
        onReasoning: @escaping @Sendable (String) -> Void,
        onContent: @escaping @Sendable (String) -> Void
    ) async throws -> AIReply {
        if cancel.isCancelled { throw LLMError.cancelled }

        switch AgentEndpointURL.validate(provider.baseURL, provider: providerKind) {
        case .accepted:
            break
        case .emptyPending:
            throw LLMError.badURL(provider.baseURL)
        case .rejected(let reason):
            throw LLMError.badURL(reason)
        }

        var bodyProvider = provider
        bodyProvider.apiKey = ""

        var tweaks = LLMRequestTweaks()
        var hints: [String] = []
        while true {
            if cancel.isCancelled { throw LLMError.cancelled }
            do {
                return try await streamOnce(
                    messages: messages,
                    provider: bodyProvider,
                    cancel: cancel,
                    tweaks: tweaks,
                    onReasoning: onReasoning,
                    onContent: onContent
                )
            } catch LLMError.http(let status, let body) where status == 400 {
                guard let hint = LLMClient.degrade(&tweaks, body: body) else {
                    let tail = hints.isEmpty ? "" : "\n" + hints.joined(separator: "\n")
                    throw LLMError.http(status: status, body: body + tail)
                }
                hints.append(hint)
            }
        }
    }

    private func streamOnce(
        messages: [ChatMessage],
        provider: ProviderSettings,
        cancel: CancelToken,
        tweaks: LLMRequestTweaks,
        onReasoning: @escaping @Sendable (String) -> Void,
        onContent: @escaping @Sendable (String) -> Void
    ) async throws -> AIReply {
        var base = provider.baseURL.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/chat/completions") else {
            throw LLMError.badURL(provider.baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        try AgentCredentialStore.authorize(&request, for: providerKind)
        request.httpBody = Data(
            LLMClient.buildRequestBody(messages: messages, provider: provider, tweaks: tweaks)
                .serialized()
                .utf8
        )

        let session = URLSession(configuration: {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 600
            cfg.timeoutIntervalForResource = 600
            return cfg
        }())
        defer { session.finishTasksAndInvalidate() }

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            if cancel.isCancelled || Task.isCancelled { throw LLMError.cancelled }
            throw LLMError.transport("网络错误：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw LLMError.transport("非 HTTP 响应")
        }
        if http.statusCode != 200 {
            var bodyBuf = ""
            for try await line in bytes.lines {
                bodyBuf += line + "\n"
                if bodyBuf.count > 8_000 { break }
            }
            if isQuotaExhaustedText(bodyBuf) || http.statusCode == 402 {
                throw LLMError.quotaExhausted(String(bodyBuf.prefix(300)))
            }
            throw LLMError.http(status: http.statusCode, body: bodyBuf)
        }

        var content = ""
        var reasoning = ""
        var usage = AIUsage()

        for try await line in bytes.lines {
            if cancel.isCancelled || Task.isCancelled { throw LLMError.cancelled }
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let chunk = try? JSONValue.parse(payload) else { continue }

            if case .object(let u) = chunk["usage"] {
                usage.promptTokens = u["prompt_tokens"]?.intValue ?? usage.promptTokens
                usage.completionTokens = u["completion_tokens"]?.intValue ?? usage.completionTokens
                usage.totalTokens = u["total_tokens"]?.intValue ?? usage.totalTokens
                if let hit = u["prompt_cache_hit_tokens"]?.intValue {
                    usage.cachedPromptTokens = hit
                } else if let cached = u["prompt_tokens_details"]?["cached_tokens"].intValue {
                    usage.cachedPromptTokens = cached
                }
            }

            guard let choices = chunk["choices"].arrayValue, let choice0 = choices.first else { continue }
            let delta = choice0["delta"]
            let rawReasoning = delta["reasoning_content"].stringValue ?? delta["reasoning"].stringValue
            if let r = rawReasoning, !r.isEmpty {
                reasoning += r
                onReasoning(r)
            }
            if let c = delta["content"].stringValue, !c.isEmpty {
                content += c
                onContent(c)
            }
        }

        return AIReply(content: content, reasoningContent: reasoning, usage: usage)
    }
}

enum AgentStreamingClientFactory {
    static func make(
        providerKind: ProviderKind,
        security: SecurityID
    ) -> any LLMStreamingClient {
#if DEBUG
        if AgentUITestFixtures.isEnabled {
            return AgentUITestFixtures.makeReplayClient(for: security)
        }
#endif
        return AgentAuthorizedStreamingClient(providerKind: providerKind)
    }

    static func makeFollowUp(
        providerKind: ProviderKind,
        security: SecurityID
    ) -> any LLMStreamingClient {
#if DEBUG
        if AgentUITestFixtures.isEnabled {
            return AgentUITestFixtures.makeFollowUpReplayClient(for: security)
        }
#endif
        return AgentAuthorizedStreamingClient(providerKind: providerKind)
    }
}
