import Foundation
import os

struct AgentScriptedLLMReply: Sendable {
    var content: String = ""
    var reasoning: String = ""
    var chunks: [String]?
    var error: LLMError?
    var delayNanoseconds: UInt64 = 0
    var chunkDelayNanoseconds: UInt64 = 0
}

final class AgentReplayStreamingClient: LLMStreamingClient, Sendable {
    private struct State: Sendable {
        var remaining: [AgentScriptedLLMReply]
        var recordedMessages: [[ChatMessage]] = []
    }

    private let state: OSAllocatedUnfairLock<State>

    init(replies: [AgentScriptedLLMReply]) {
        state = OSAllocatedUnfairLock(initialState: State(remaining: replies))
    }

    var recordedMessages: [[ChatMessage]] {
        state.withLock { $0.recordedMessages }
    }

    var callCount: Int {
        state.withLock { $0.recordedMessages.count }
    }

    func recordedUserTexts(at callIndex: Int) -> [String] {
        state.withLock { state in
            guard state.recordedMessages.indices.contains(callIndex) else { return [] }
            return state.recordedMessages[callIndex].filter { $0.role == "user" }.map(\.content)
        }
    }

    func streamChat(
        messages: [ChatMessage],
        provider: ProviderSettings,
        cancel: CancelToken,
        onReasoning: @escaping @Sendable (String) -> Void,
        onContent: @escaping @Sendable (String) -> Void
    ) async throws -> AIReply {
        let reply = state.withLock { state -> AgentScriptedLLMReply? in
            state.recordedMessages.append(messages)
            return state.remaining.isEmpty ? nil : state.remaining.removeFirst()
        }

        if cancel.isCancelled { throw LLMError.cancelled }
        guard let reply else { throw LLMError.transport("replay exhausted") }
        if reply.delayNanoseconds > 0 {
            do {
                try await Task.sleep(nanoseconds: reply.delayNanoseconds)
            } catch is CancellationError {
                throw LLMError.cancelled
            }
        }
        if cancel.isCancelled { throw LLMError.cancelled }
        if let error = reply.error { throw error }

        if !reply.reasoning.isEmpty { onReasoning(reply.reasoning) }
        let chunks = reply.chunks ?? (reply.content.isEmpty ? [] : [reply.content])
        for (index, chunk) in chunks.enumerated() {
            if cancel.isCancelled { throw LLMError.cancelled }
            if !chunk.isEmpty { onContent(chunk) }
            if index < chunks.count - 1, reply.chunkDelayNanoseconds > 0 {
                do {
                    try await Task.sleep(nanoseconds: reply.chunkDelayNanoseconds)
                } catch is CancellationError {
                    throw LLMError.cancelled
                }
            }
        }
        return AIReply(content: reply.content, reasoningContent: reply.reasoning, usage: AIUsage())
    }
}
