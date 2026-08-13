import Foundation

enum AgentSettingsProviderOptions {
    static let all: [ProviderKind] = Array(ProviderKind.allCases)
}

extension ProviderKind: Identifiable {
    var id: String { rawValue }
}

extension DecisionStance: Identifiable {
    var id: String { rawValue }
}

struct AgentProviderDefaults: Equatable {
    var baseURL: String
    var model: String
    var contextWindow: Int

    static func snapshot(for kind: ProviderKind) -> AgentProviderDefaults {
        AgentProviderDefaults(
            baseURL: kind.defaultBaseURL,
            model: kind.defaultModel,
            contextWindow: kind.defaultContextWindow
        )
    }
}

struct AgentNonSecretSettings: Equatable {
    var providerKind: ProviderKind
    var baseURL: String
    var model: String
    var contextWindow: Int
    var decisionStance: DecisionStance

    static var productDefault: AgentNonSecretSettings {
        let kind = ProviderKind.deepseek
        let defaults = AgentProviderDefaults.snapshot(for: kind)
        return AgentNonSecretSettings(
            providerKind: kind,
            baseURL: defaults.baseURL,
            model: defaults.model,
            contextWindow: defaults.contextWindow,
            decisionStance: .conservative
        )
    }
}

enum AgentSettingsReducer {
    static func switchProvider(_ settings: AgentNonSecretSettings, to kind: ProviderKind) -> AgentNonSecretSettings {
        guard kind != settings.providerKind else { return settings }
        let defaults = AgentProviderDefaults.snapshot(for: kind)
        var next = settings
        next.providerKind = kind
        next.baseURL = defaults.baseURL
        next.model = defaults.model
        next.contextWindow = defaults.contextWindow
        return next
    }
}

enum AgentNonSecretSettingsPersistence {
    static let providerKindKey = "finance.agent.settings.providerKind"
    static let baseURLKey = "finance.agent.settings.baseURL"
    static let modelKey = "finance.agent.settings.model"
    static let contextWindowKey = "finance.agent.settings.contextWindow"
    static let decisionStanceKey = "finance.agent.settings.decisionStance"

    static let allKeys = [
        providerKindKey,
        baseURLKey,
        modelKey,
        contextWindowKey,
        decisionStanceKey,
    ]

    static func load(from defaults: UserDefaults = .standard) -> AgentNonSecretSettings {
        var settings = AgentNonSecretSettings.productDefault
        if let raw = defaults.string(forKey: providerKindKey),
           let kind = ProviderKind(rawValue: raw) {
            settings.providerKind = kind
            let snapshot = AgentProviderDefaults.snapshot(for: kind)
            settings.baseURL = snapshot.baseURL
            settings.model = snapshot.model
            settings.contextWindow = snapshot.contextWindow
        }
        if defaults.object(forKey: baseURLKey) != nil {
            let stored = defaults.string(forKey: baseURLKey) ?? ""
            switch AgentEndpointURL.validate(stored, provider: settings.providerKind) {
            case .accepted, .emptyPending:
                settings.baseURL = stored.trimmingCharacters(in: .whitespacesAndNewlines)
            case .rejected:
                break
            }
        }
        if let model = defaults.string(forKey: modelKey) {
            settings.model = model
        }
        if defaults.object(forKey: contextWindowKey) != nil {
            let window = defaults.integer(forKey: contextWindowKey)
            if window > 0 { settings.contextWindow = window }
        }
        if let raw = defaults.string(forKey: decisionStanceKey),
           let stance = DecisionStance(rawValue: raw) {
            settings.decisionStance = stance
        }
        return settings
    }

    static func save(_ settings: AgentNonSecretSettings, to defaults: UserDefaults = .standard) {
        defaults.set(settings.providerKind.rawValue, forKey: providerKindKey)
        defaults.set(settings.baseURL, forKey: baseURLKey)
        defaults.set(settings.model, forKey: modelKey)
        defaults.set(settings.contextWindow, forKey: contextWindowKey)
        defaults.set(settings.decisionStance.rawValue, forKey: decisionStanceKey)
    }
}

@MainActor
final class AgentSettingsStore: ObservableObject {
    @Published private(set) var settings: AgentNonSecretSettings
    @Published private(set) var catalog: AgentModelCatalog.State
    @Published private(set) var credentialStatus: AgentCredentialStatus
    @Published private(set) var isRefreshingModels = false
    @Published private(set) var baseURLRejection: String?
    @Published private(set) var credentialFailure: String?
    @Published private(set) var apiKeySaveFailure: String?
    private var refreshGeneration = 0

    var providerKind: ProviderKind { settings.providerKind }
    var baseURL: String { settings.baseURL }
    var model: String { settings.model }
    var contextWindow: Int { settings.contextWindow }
    var decisionStance: DecisionStance { settings.decisionStance }
    var displayedModels: [String] { catalog.displayed }
    var modelRefreshFailure: String? { catalog.failureMessage }

    init() {
        let loaded = AgentNonSecretSettingsPersistence.load()
        settings = loaded
        catalog = AgentModelCatalog.State(builtIn: AgentModelCatalog.builtIn(for: loaded.providerKind))
        credentialStatus = AgentCredentialStore.status(for: loaded.providerKind)
    }

    func selectProvider(_ kind: ProviderKind) {
        guard kind != settings.providerKind else { return }
        refreshGeneration += 1
        isRefreshingModels = false
        settings = AgentSettingsReducer.switchProvider(settings, to: kind)
        catalog = AgentModelCatalog.State(builtIn: AgentModelCatalog.builtIn(for: kind))
        baseURLRejection = nil
        credentialFailure = nil
        apiKeySaveFailure = nil
        persist()
        reloadCredentialStatus()
    }

    func setBaseURL(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch AgentEndpointURL.validate(trimmed, provider: settings.providerKind) {
        case .accepted, .emptyPending:
            settings.baseURL = trimmed
            baseURLRejection = nil
            persist()
        case .rejected(let reason):
            baseURLRejection = reason
        }
    }

    func selectModel(_ name: String) {
        settings.model = name.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }

    func selectDecisionStance(_ stance: DecisionStance) {
        settings.decisionStance = stance
        persist()
    }

    func deleteAPIKey() {
        do {
            try AgentCredentialStore.delete(for: settings.providerKind)
            credentialFailure = nil
        } catch {
            credentialFailure = "删除 API Key 失败"
        }
        reloadCredentialStatus()
    }

    @discardableResult
    func saveAPIKey(_ secret: String) -> Bool {
        do {
            try AgentCredentialStore.save(secret, for: settings.providerKind)
            apiKeySaveFailure = nil
            credentialFailure = nil
            reloadCredentialStatus()
            return true
        } catch {
            apiKeySaveFailure = "保存 API Key 失败"
            reloadCredentialStatus()
            return false
        }
    }

    func clearAPIKeySaveFailure() {
        apiKeySaveFailure = nil
    }

    func reloadCredentialStatus() {
        credentialStatus = AgentCredentialStore.status(for: settings.providerKind)
    }

    func refreshModels() async {
        let generation = refreshGeneration
        let provider = settings.providerKind
        guard !isRefreshingModels else { return }
        isRefreshingModels = true
        defer {
            if generation == refreshGeneration {
                isRefreshingModels = false
            }
        }

        switch AgentEndpointURL.validate(settings.baseURL, provider: provider) {
        case .emptyPending:
            guard generation == refreshGeneration else { return }
            catalog = AgentModelCatalog.applyFailure(catalog, message: "请先填写 HTTPS 基址")
            return
        case .rejected(let reason):
            guard generation == refreshGeneration else { return }
            catalog = AgentModelCatalog.applyFailure(catalog, message: reason)
            return
        case .accepted(let base):
            guard let url = AgentModelCatalog.modelsURL(from: base) else {
                guard generation == refreshGeneration else { return }
                catalog = AgentModelCatalog.applyFailure(
                    catalog,
                    message: AgentEndpointURL.Rejection.notAbsoluteHTTPS.reason
                )
                return
            }
            let result = await AgentModelCatalogRefresh.perform(url: url, provider: provider)
            guard generation == refreshGeneration, settings.providerKind == provider else { return }
            switch result {
            case .success(let remote):
                catalog = AgentModelCatalog.applySuccess(catalog, remote: remote)
                if settings.model.isEmpty, let first = catalog.displayed.first {
                    settings.model = first
                    persist()
                }
            case .failure(let error):
                catalog = AgentModelCatalog.applyFailure(catalog, message: error.message)
            }
        }
    }

    func coreSettings() -> AgentCoreSettings {
        var core = AgentCoreSettings()
        core.provider.model = settings.model
        core.provider.baseURL = settings.baseURL
        core.provider.contextWindow = settings.contextWindow
        core.general.decisionStance = settings.decisionStance
        return core
    }

    private func persist() {
        AgentNonSecretSettingsPersistence.save(settings)
    }
}
