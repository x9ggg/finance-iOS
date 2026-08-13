import Security
import XCTest
@testable import Finance

@MainActor
final class FinanceAgentSettingsAndCredentialsTests: XCTestCase {
    private let persistedKeys = AgentNonSecretSettingsPersistence.allKeys

    override func tearDown() {
        super.tearDown()
        for kind in ProviderKind.allCases {
            try? AgentCredentialStore.delete(for: kind)
        }
    }

    // MARK: - Provider defaults

    func testProviderOptionsAreExactlyProviderKindAllCases() {
        XCTAssertEqual(AgentSettingsProviderOptions.all, Array(ProviderKind.allCases))
        XCTAssertEqual(
            AgentSettingsProviderOptions.all.map(\.rawValue),
            ["deepseek", "openai", "grok", "kimi", "qwen", "glm", "claude", "generic"]
        )
    }

    func testSwitchingProviderResetsEndpointModelAndDerivedContextWindow() {
        var settings = AgentNonSecretSettings.productDefault
        XCTAssertEqual(settings.providerKind, .deepseek)
        XCTAssertEqual(settings.baseURL, ProviderKind.deepseek.defaultBaseURL)
        XCTAssertEqual(settings.model, ProviderKind.deepseek.defaultModel)
        XCTAssertEqual(settings.contextWindow, ProviderKind.deepseek.defaultContextWindow)

        settings.baseURL = "https://custom.example/v1"
        settings.model = "hand-typed"
        settings.contextWindow = 12
        settings = AgentSettingsReducer.switchProvider(settings, to: .openai)

        let expected = AgentProviderDefaults.snapshot(for: .openai)
        XCTAssertEqual(settings.providerKind, .openai)
        XCTAssertEqual(settings.baseURL, expected.baseURL)
        XCTAssertEqual(settings.model, expected.model)
        XCTAssertEqual(settings.contextWindow, expected.contextWindow)
        XCTAssertEqual(settings.baseURL, "https://api.openai.com/v1")
        XCTAssertEqual(settings.model, "gpt-5.1")
        XCTAssertEqual(settings.contextWindow, 400_000)
    }

    func testClaudeSwitchLeavesEmptyBaseURLAndDoesNotFillOfficialEndpoint() {
        let switched = AgentSettingsReducer.switchProvider(.productDefault, to: .claude)
        XCTAssertEqual(switched.baseURL, "")
        XCTAssertEqual(switched.baseURL, ProviderKind.claude.defaultBaseURL)
        XCTAssertEqual(switched.model, ProviderKind.claude.defaultModel)
        XCTAssertEqual(switched.contextWindow, ProviderKind.claude.defaultContextWindow)
        XCTAssertFalse(switched.baseURL.lowercased().contains("anthropic"))
        XCTAssertFalse(ProviderKind.claude.defaultBaseURL.lowercased().contains("anthropic"))

        let generic = AgentSettingsReducer.switchProvider(switched, to: .generic)
        XCTAssertEqual(generic.baseURL, "")
        XCTAssertEqual(generic.model, "")
    }

    func testReselectingCurrentProviderDoesNotResetCustomEndpointOrModel() {
        var settings = AgentNonSecretSettings.productDefault
        settings.baseURL = "https://custom.example/v1"
        settings.model = "hand-typed"
        settings.contextWindow = 12
        let same = AgentSettingsReducer.switchProvider(settings, to: .deepseek)
        XCTAssertEqual(same, settings)

        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()
        let store = AgentSettingsStore()
        store.setBaseURL("https://custom.example/v1")
        store.selectModel("hand-typed")
        store.selectProvider(.deepseek)
        XCTAssertEqual(store.baseURL, "https://custom.example/v1")
        XCTAssertEqual(store.model, "hand-typed")
    }

    // MARK: - HTTPS validation

    func testEmptyBaseURLIsPendingOnlyForClaudeAndGeneric() {
        for kind in ProviderKind.allCases {
            let allowsEmpty = (kind == .claude || kind == .generic)
            XCTAssertEqual(AgentEndpointURL.allowsEmpty(kind), allowsEmpty, kind.rawValue)
            if allowsEmpty {
                XCTAssertEqual(AgentEndpointURL.validate("", provider: kind), .emptyPending)
            } else {
                XCTAssertEqual(
                    AgentEndpointURL.validate("", provider: kind),
                    .rejected(reason: "基址不能为空"),
                    kind.rawValue
                )
            }
        }
        XCTAssertEqual(AgentEndpointURL.validate("   ", provider: .generic), .emptyPending)
    }

    func testNonEmptyBaseURLMustBeAbsoluteHTTPSWithHost() {
        XCTAssertEqual(
            AgentEndpointURL.validate("https://api.deepseek.com", provider: .deepseek),
            .accepted(URL(string: "https://api.deepseek.com")!)
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("  https://api.deepseek.com  ", provider: .deepseek),
            .accepted(URL(string: "https://api.deepseek.com")!)
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("http://api.deepseek.com", provider: .deepseek),
            .rejected(reason: "仅允许 HTTPS，已拒绝 HTTP")
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("HTTP://api.deepseek.com", provider: .deepseek),
            .rejected(reason: "仅允许 HTTPS，已拒绝 HTTP")
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("ftp://api.deepseek.com", provider: .generic),
            .rejected(reason: "仅允许 HTTPS")
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("https://", provider: .claude),
            .rejected(reason: "基址缺少主机名")
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("api.deepseek.com", provider: .deepseek),
            .rejected(reason: "基址必须是绝对 HTTPS URL")
        )
        XCTAssertEqual(
            AgentEndpointURL.validate("/v1", provider: .generic),
            .rejected(reason: "基址必须是绝对 HTTPS URL")
        )
    }

    // MARK: - Model catalog

    func testBuiltInModelsComeFromSuggestedModels() {
        for kind in ProviderKind.allCases {
            XCTAssertEqual(AgentModelCatalog.builtIn(for: kind), kind.suggestedModels)
        }
    }

    func testSuccessfulRefreshMergesRemoteIDsWithSuggestedAndDedupesStably() {
        let merged = AgentModelCatalog.merge(
            suggested: ["deepseek-v4-flash", "deepseek-v4"],
            remote: ["deepseek-v4", "deepseek-r1", "deepseek-v4-flash", "  ", "deepseek-r1"]
        )
        XCTAssertEqual(merged, ["deepseek-v4-flash", "deepseek-v4", "deepseek-r1"])

        var failed = AgentModelCatalog.State(builtIn: ["a", "b"], failureMessage: "刷新失败：网络错误")
        failed = AgentModelCatalog.applySuccess(failed, remote: ["b", "c"])
        XCTAssertEqual(failed.displayed, ["a", "b", "c"])
        XCTAssertNil(failed.failureMessage)
        XCTAssertEqual(failed.remote, ["b", "c"])
    }

    func testRefreshFailureKeepsBuiltInAndPreviousRemoteAndRecordsOneLine() {
        var state = AgentModelCatalog.applySuccess(
            AgentModelCatalog.State(builtIn: ["a", "b"]),
            remote: ["c"]
        )
        state = AgentModelCatalog.applyFailure(state, message: "刷新失败：网络错误")
        XCTAssertEqual(state.builtIn, ["a", "b"])
        XCTAssertEqual(state.remote, ["c"])
        XCTAssertEqual(state.displayed, ["a", "b", "c"])
        XCTAssertEqual(state.failureMessage, "刷新失败：网络错误")
    }

    func testRemoteModelParseAndModelsURLArePure() throws {
        let payload = Data(#"{"data":[{"id":"gpt-5.1"},{"id":"extra-model"},{"object":"model"}]}"#.utf8)
        XCTAssertEqual(try AgentModelCatalog.parseRemoteIDs(from: payload), ["gpt-5.1", "extra-model"])

        let url = try XCTUnwrap(AgentModelCatalog.modelsURL(from: URL(string: "https://api.openai.com/v1")!))
        XCTAssertEqual(url.absoluteString, "https://api.openai.com/v1/models")
        XCTAssertEqual(url.scheme, "https")

        let trimmed = try XCTUnwrap(AgentModelCatalog.modelsURL(from: URL(string: "https://api.openai.com/v1/")!))
        XCTAssertEqual(trimmed.absoluteString, "https://api.openai.com/v1/models")

        XCTAssertThrowsError(try AgentModelCatalog.parseRemoteIDs(from: Data("not-json".utf8))) { error in
            XCTAssertEqual(error as? AgentModelCatalogRefreshError, .unparseable)
        }
        XCTAssertThrowsError(try AgentModelCatalog.parseRemoteIDs(from: Data("{}".utf8))) { error in
            XCTAssertEqual(error as? AgentModelCatalogRefreshError, .unparseable)
        }
    }

    func testRefreshErrorMessagesMatchTicketCopy() {
        XCTAssertEqual(AgentModelCatalogRefreshError.missingKey.message, "未设置 API Key")
        XCTAssertEqual(AgentModelCatalogRefreshError.unparseable.message, "刷新失败：响应无法解析")
        XCTAssertEqual(AgentModelCatalogRefreshError.httpStatus(401).message, "刷新失败：鉴权失败")
        XCTAssertEqual(AgentModelCatalogRefreshError.httpStatus(403).message, "刷新失败：鉴权失败")
        XCTAssertEqual(AgentModelCatalogRefreshError.httpStatus(500).message, "刷新失败：HTTP 500")
        XCTAssertEqual(AgentModelCatalogRefreshError.network.message, "刷新失败：网络错误")
    }

    func testEmptyBaseURLRefreshKeepsBuiltInListAndRecordsFailure() async {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        store.selectProvider(.claude)
        await store.refreshModels()
        XCTAssertEqual(store.displayedModels, ProviderKind.claude.suggestedModels)
        XCTAssertEqual(store.modelRefreshFailure, "请先填写 HTTPS 基址")
    }

    func testRemoteCatalogIsMemoryOnlyAcrossStoreRebuild() {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        XCTAssertEqual(
            Set(AgentNonSecretSettingsPersistence.allKeys),
            [
                "finance.agent.settings.providerKind",
                "finance.agent.settings.baseURL",
                "finance.agent.settings.model",
                "finance.agent.settings.contextWindow",
                "finance.agent.settings.decisionStance",
            ]
        )

        let first = AgentSettingsStore()
        first.selectDecisionStance(.balanced)
        XCTAssertEqual(first.displayedModels, ProviderKind.deepseek.suggestedModels)

        let rebuilt = AgentSettingsStore()
        XCTAssertEqual(rebuilt.displayedModels, ProviderKind.deepseek.suggestedModels)
        XCTAssertNil(rebuilt.modelRefreshFailure)
        for key in AgentNonSecretSettingsPersistence.allKeys {
            XCTAssertFalse(key.lowercased().contains("remote"))
        }
    }

    // MARK: - Stance default and non-secret persistence

    func testDecisionStanceDefaultsToConservativeAndSurvivesStoreRebuild() {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let initial = AgentSettingsStore()
        XCTAssertEqual(initial.decisionStance, .conservative)
        XCTAssertEqual(AgentNonSecretSettings.productDefault.decisionStance, .conservative)

        initial.selectDecisionStance(.aggressive)
        XCTAssertEqual(AgentSettingsStore().decisionStance, .aggressive)

        initial.selectProvider(.kimi)
        let rebuilt = AgentSettingsStore()
        XCTAssertEqual(rebuilt.providerKind, .kimi)
        XCTAssertEqual(rebuilt.baseURL, ProviderKind.kimi.defaultBaseURL)
        XCTAssertEqual(rebuilt.model, ProviderKind.kimi.defaultModel)
        XCTAssertEqual(rebuilt.contextWindow, ProviderKind.kimi.defaultContextWindow)
        XCTAssertEqual(rebuilt.decisionStance, .aggressive)
    }

    func testInvalidBaseURLIsRejectedAndNotPersisted() {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        let original = store.baseURL
        store.setBaseURL("http://example.com")
        XCTAssertEqual(store.baseURL, original)
        XCTAssertEqual(store.baseURLRejection, AgentEndpointURL.Rejection.httpForbidden.reason)
        XCTAssertEqual(AgentSettingsStore().baseURL, original)

        store.selectProvider(.claude)
        store.setBaseURL("")
        XCTAssertEqual(store.baseURL, "")
        XCTAssertNil(store.baseURLRejection)
        store.setBaseURL("https://gateway.example/v1")
        XCTAssertEqual(store.baseURL, "https://gateway.example/v1")
        XCTAssertEqual(AgentSettingsStore().baseURL, "https://gateway.example/v1")
    }

    func testCoreSettingsMappingKeepsCredentialEmptyAndUsesStoreStance() {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        store.selectDecisionStance(.aggressive)
        let core = store.coreSettings()
        XCTAssertEqual(core.general.decisionStance, .aggressive)
        XCTAssertEqual(core.provider.apiKey, "")
        XCTAssertEqual(core.provider.model, store.model)
        XCTAssertEqual(core.provider.baseURL, store.baseURL)
        XCTAssertEqual(core.provider.contextWindow, store.contextWindow)
    }

    func testLoadDiscardsInvalidBaseURLAndUnknownProviderOrStance() {
        let suiteName = "finance.agent.settings.codec.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("not-a-provider", forKey: AgentNonSecretSettingsPersistence.providerKindKey)
        defaults.set("http://example.com", forKey: AgentNonSecretSettingsPersistence.baseURLKey)
        defaults.set("not-a-stance", forKey: AgentNonSecretSettingsPersistence.decisionStanceKey)
        let fallback = AgentNonSecretSettingsPersistence.load(from: defaults)
        XCTAssertEqual(fallback.providerKind, .deepseek)
        XCTAssertEqual(fallback.decisionStance, .conservative)
        XCTAssertEqual(fallback.baseURL, ProviderKind.deepseek.defaultBaseURL)

        defaults.set(ProviderKind.openai.rawValue, forKey: AgentNonSecretSettingsPersistence.providerKindKey)
        defaults.set("http://api.openai.com/v1", forKey: AgentNonSecretSettingsPersistence.baseURLKey)
        defaults.set("not-a-stance", forKey: AgentNonSecretSettingsPersistence.decisionStanceKey)
        let openai = AgentNonSecretSettingsPersistence.load(from: defaults)
        XCTAssertEqual(openai.providerKind, .openai)
        XCTAssertEqual(openai.baseURL, ProviderKind.openai.defaultBaseURL)
        XCTAssertEqual(openai.decisionStance, .conservative)
    }

    func testSelectedModelSurvivesStoreRebuild() {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        store.selectModel("hand-typed-model")
        XCTAssertEqual(AgentSettingsStore().model, "hand-typed-model")
    }

    func testPersistedNonSecretSettingsNeverContainAPIKeyMaterial() {
        let suiteName = "finance.agent.settings.codec.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        var settings = AgentNonSecretSettings.productDefault
        settings.decisionStance = .balanced
        AgentNonSecretSettingsPersistence.save(settings, to: defaults)

        let loaded = AgentNonSecretSettingsPersistence.load(from: defaults)
        XCTAssertEqual(loaded.decisionStance, .balanced)
        XCTAssertEqual(loaded.providerKind, .deepseek)

        let domain = defaults.persistentDomain(forName: suiteName) ?? [:]
        XCTAssertEqual(Set(domain.keys), Set(AgentNonSecretSettingsPersistence.allKeys))
        for key in domain.keys {
            XCTAssertFalse(key.lowercased().contains("apikey"))
            XCTAssertFalse(key.lowercased().contains("api_key"))
            XCTAssertFalse(key.lowercased().contains("secret"))
        }
        for value in domain.values {
            let text = String(describing: value).lowercased()
            XCTAssertFalse(text.contains("sk-"))
            XCTAssertFalse(text.contains("bearer "))
        }
    }

    // MARK: - Keychain product boundary

    func testKeychainSaveExistenceMaskDeleteAndAccessibility() throws {
        try AgentCredentialStore.delete(for: .generic)
        XCTAssertFalse(AgentCredentialStore.status(for: .generic).exists)
        XCTAssertNil(AgentCredentialStore.status(for: .generic).mask)

        let secret = "sk-test-\(UUID().uuidString)-boundary"
        try AgentCredentialStore.save(secret, for: .generic)

        let status = AgentCredentialStore.status(for: .generic)
        XCTAssertTrue(status.exists)
        XCTAssertEqual(status.mask, MaskSecret.mask(secret))
        XCTAssertNotEqual(status.mask, secret)
        XCTAssertFalse((status.mask ?? "").contains(secret))

        let attributes = try inspectCredentialAttributes(
            service: "com.nineofour.finance.agent.credential",
            account: "api-key.generic"
        )
        XCTAssertEqual(
            attributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
        let synchronizable = attributes[kSecAttrSynchronizable as String]
        if let flag = synchronizable as? Bool {
            XCTAssertFalse(flag)
        } else if let number = synchronizable as? NSNumber {
            XCTAssertEqual(number.intValue, 0)
        } else {
            XCTAssertNil(synchronizable)
        }
        XCTAssertEqual(attributes[kSecAttrLabel as String] as? String, MaskSecret.mask(secret))
        XCTAssertNil(attributes[kSecValueData as String])

        try AgentCredentialStore.delete(for: .generic)
        XCTAssertFalse(AgentCredentialStore.status(for: .generic).exists)
        XCTAssertNil(AgentCredentialStore.status(for: .generic).mask)
    }

    func testAuthorizerWritesHeaderWithoutAPlaintextReturningProductAPI() throws {
        let secret = "sk-auth-\(UUID().uuidString)"
        try AgentCredentialStore.save(secret, for: .generic)
        defer { try? AgentCredentialStore.delete(for: .generic) }

        var request = URLRequest(url: URL(string: "https://example.invalid/v1/models")!)
        try AgentCredentialStore.authorize(&request, for: .generic)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secret)")

        let replacement = "sk-auth-replacement-\(UUID().uuidString)"
        try AgentCredentialStore.save(replacement, for: .generic)
        var overwritten = URLRequest(url: URL(string: "https://example.invalid/v1/models")!)
        try AgentCredentialStore.authorize(&overwritten, for: .generic)
        XCTAssertEqual(overwritten.value(forHTTPHeaderField: "Authorization"), "Bearer \(replacement)")

        let source = try credentialStoreSource()
        XCTAssertNil(
            source.range(
                of: #"static func (read|load|get|fetch|plaintext|secret|apiKey|keyData|currentAPIKey)\b"#,
                options: .regularExpression
            ),
            "Credential product API must not expose a plaintext read/load/get/fetch path"
        )
        let returning = try NSRegularExpression(
            pattern: #"func ([A-Za-z0-9_]+)\([^)]*\)(?: throws)? -> (String\??|Data\??)"#
        )
        let nsSource = source as NSString
        let matches = returning.matches(in: source, range: NSRange(location: 0, length: nsSource.length))
        let names = matches.map { nsSource.substring(with: $0.range(at: 1)) }
        XCTAssertEqual(names, ["accountName"], "Only accountName may return String; no secret-returning API")
        XCTAssertTrue(source.contains("func authorize(_ request: inout URLRequest"))
        XCTAssertFalse(source.contains("func authorize(_ request: inout URLRequest, for kind: ProviderKind) -> String"))
        XCTAssertFalse(source.contains("UserDefaults"))
        XCTAssertFalse(source.contains("AppPrivacyLogger"))
        XCTAssertFalse(source.contains("print("))
    }

    func testEmptySecretAndMissingKeyAreRejectedWithoutWritingAuthorization() {
        XCTAssertThrowsError(try AgentCredentialStore.save("", for: .generic)) { error in
            XCTAssertEqual(error as? AgentCredentialStoreError, .emptySecret)
        }
        XCTAssertThrowsError(try AgentCredentialStore.save("   ", for: .generic)) { error in
            XCTAssertEqual(error as? AgentCredentialStoreError, .emptySecret)
        }

        var request = URLRequest(url: URL(string: "https://example.invalid/v1/models")!)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertThrowsError(try AgentCredentialStore.authorize(&request, for: .generic)) { error in
            XCTAssertEqual(error as? AgentCredentialStoreError, .missing)
        }
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testCredentialDisplayValueAndStoreDeleteAndCoreSettingsStayEmpty() throws {
        XCTAssertEqual(AgentCredentialStatus(exists: false, mask: nil).displayValue, "未设置")

        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        let secret = "sk-display-\(UUID().uuidString)"
        try AgentCredentialStore.save(secret, for: store.providerKind)
        store.reloadCredentialStatus()
        XCTAssertEqual(store.credentialStatus.displayValue, MaskSecret.mask(secret))
        XCTAssertEqual(store.coreSettings().provider.apiKey, "")

        store.deleteAPIKey()
        XCTAssertFalse(store.credentialStatus.exists)
        XCTAssertNil(store.credentialFailure)
        XCTAssertEqual(store.credentialStatus.displayValue, "未设置")
        XCTAssertEqual(store.coreSettings().provider.apiKey, "")
    }

    func testCredentialsAreIsolatedPerProvider() throws {
        let genericSecret = "sk-generic-\(UUID().uuidString)"
        let claudeSecret = "sk-claude-\(UUID().uuidString)"
        try AgentCredentialStore.save(genericSecret, for: .generic)
        try AgentCredentialStore.save(claudeSecret, for: .claude)

        XCTAssertEqual(AgentCredentialStore.status(for: .generic).mask, MaskSecret.mask(genericSecret))
        XCTAssertEqual(AgentCredentialStore.status(for: .claude).mask, MaskSecret.mask(claudeSecret))

        let genericAttrs = try inspectCredentialAttributes(
            service: "com.nineofour.finance.agent.credential",
            account: "api-key.generic"
        )
        let claudeAttrs = try inspectCredentialAttributes(
            service: "com.nineofour.finance.agent.credential",
            account: "api-key.claude"
        )
        XCTAssertEqual(genericAttrs[kSecAttrLabel as String] as? String, MaskSecret.mask(genericSecret))
        XCTAssertEqual(claudeAttrs[kSecAttrLabel as String] as? String, MaskSecret.mask(claudeSecret))

        var genericRequest = URLRequest(url: URL(string: "https://example.invalid/v1/models")!)
        var claudeRequest = URLRequest(url: URL(string: "https://example.invalid/v1/models")!)
        try AgentCredentialStore.authorize(&genericRequest, for: .generic)
        try AgentCredentialStore.authorize(&claudeRequest, for: .claude)
        XCTAssertEqual(genericRequest.value(forHTTPHeaderField: "Authorization"), "Bearer \(genericSecret)")
        XCTAssertEqual(claudeRequest.value(forHTTPHeaderField: "Authorization"), "Bearer \(claudeSecret)")

        try AgentCredentialStore.delete(for: .generic)
        XCTAssertFalse(AgentCredentialStore.status(for: .generic).exists)
        XCTAssertTrue(AgentCredentialStore.status(for: .claude).exists)
    }

    func testSettingsIdentifiersExistAndKeySheetIsAbsent() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let meView = try String(contentsOf: root.appendingPathComponent("Finance/Views/MeView.swift"), encoding: .utf8)
        let detail = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Views/SmartAnalysisSettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(meView.contains("identifier: \"smart-analysis\""))
        XCTAssertTrue(meView.contains("settings.group.\\(identifier)"))
        XCTAssertTrue(detail.contains("identifier: \"smart-analysis.api-key\""))
        XCTAssertTrue(detail.contains("identifier: \"smart-analysis.api-key.delete\""))
        XCTAssertFalse(detail.contains(".sheet("))
        XCTAssertFalse(meView.contains(".sheet("))
    }

    func testSavedKeyDoesNotEnterDefaults() throws {
        let persisted = snapshotPersistedKeys()
        defer { restorePersistedKeys(persisted) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        let secret = "sk-defaults-\(UUID().uuidString)"
        try AgentCredentialStore.save(secret, for: store.providerKind)
        defer { try? AgentCredentialStore.delete(for: store.providerKind) }
        store.reloadCredentialStatus()
        XCTAssertTrue(store.credentialStatus.exists)
        XCTAssertNotEqual(store.credentialStatus.mask, secret)

        for key in AgentNonSecretSettingsPersistence.allKeys {
            let value = UserDefaults.standard.object(forKey: key)
            XCTAssertFalse(
                String(describing: value ?? "").contains(secret),
                "UserDefaults leaked key via \(key)"
            )
        }
    }

    // MARK: - Persistence helpers

    private func snapshotPersistedKeys() -> [String: Any?] {
        var snapshot: [String: Any?] = [:]
        for key in persistedKeys {
            snapshot[key] = UserDefaults.standard.object(forKey: key)
        }
        return snapshot
    }

    private func restorePersistedKeys(_ snapshot: [String: Any?]) {
        for (key, value) in snapshot {
            if let value {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    private func clearPersistedKeys() {
        for key in persistedKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func inspectCredentialAttributes(service: String, account: String) throws -> [String: Any] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        XCTAssertEqual(status, errSecSuccess)
        return try XCTUnwrap(item as? [String: Any])
    }

    private func credentialStoreSource() throws -> String {
        try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Finance/Agent/Bridge/AgentCredentialStore.swift"),
            encoding: .utf8
        )
    }
}
