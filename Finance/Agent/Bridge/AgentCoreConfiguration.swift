import Foundation

/// Runtime-only provider configuration consumed by the mechanically ported Core.
/// `apiKey` is deliberately absent from CodingKeys: this type cannot persist or
/// restore the plaintext credential. The keychain bridge is delivered separately.
struct ProviderSettings: Codable, Equatable, Sendable {
    var model: String = "deepseek-v4-flash"
    var baseURL: String = "https://api.deepseek.com"
    var apiKey: String = ""
    var thinking: Bool = true
    var reasoningEffort: String = "high"
    var contextWindow: Int = 128_000
    var maxOutputTokensOverride: Int? = nil

    enum CodingKeys: String, CodingKey {
        case model, thinking
        case baseURL = "base_url"
        case reasoningEffort = "reasoning_effort"
        case contextWindow = "context_window"
    }
}

enum DecisionStance: String, Codable, CaseIterable, Sendable {
    case conservative, balanced, aggressive
    case extremeAggressive = "extreme_aggressive"

    var label: String {
        switch self {
        case .conservative: return "保守"
        case .balanced: return "均衡"
        case .aggressive: return "激进"
        case .extremeAggressive: return "极度激进"
        }
    }
}

struct AgentGeneralSettings: Codable, Equatable, Sendable {
    var decisionStance: DecisionStance = .balanced
    var enableNextBarPrediction: Bool = false
}

struct AgentPromptSettings: Codable, Equatable, Sendable {
    var stage2LoadFullStrategyLibrary: Bool = false
    var stage1InjectPatternBriefs: Bool = true
}

struct AgentValidationSettings: Codable, Equatable, Sendable {
    var retryEnabled: Bool = true
    var retryMax: Int = 2
    var retryMaxSemantic: Int = 1
    var retryStage2: Bool = true
}

/// Minimal settings aggregate at the port boundary. It intentionally owns no
/// persistence and has no dependency on the app's existing global AppSettings.
struct AgentCoreSettings: Codable, Equatable, Sendable {
    var provider = ProviderSettings()
    var general = AgentGeneralSettings()
    var prompt = AgentPromptSettings()
    var validation = AgentValidationSettings()
}
