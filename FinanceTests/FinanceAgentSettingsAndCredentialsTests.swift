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
#if os(iOS)
        XCTAssertEqual(
            attributes[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
#else
        if let accessible = attributes[kSecAttrAccessible as String] as? String {
            XCTAssertEqual(accessible, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        }
#endif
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

    func testKeySheetAndSettingsFootnotesMatchWhenUnlockedAccessibility() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let store = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Bridge/AgentCredentialStore.swift"),
            encoding: .utf8
        )
        let sheet = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Views/AgentAPIKeySheetView.swift"),
            encoding: .utf8
        )
        let settings = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Views/SmartAnalysisSettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(store.contains("kSecAttrAccessibleWhenUnlockedThisDeviceOnly"))
        XCTAssertFalse(store.contains("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly"))
        XCTAssertTrue(sheet.contains("仅在设备解锁时可访问"))
        XCTAssertTrue(settings.contains("仅在设备解锁时可访问"))
        XCTAssertFalse(sheet.contains("首次解锁后"))
        XCTAssertFalse(settings.contains("解锁后可访问、仅限本机"))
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

        let tester = try agentSource("Finance/Agent/Bridge/AgentConnectionTest.swift")
        XCTAssertNil(
            tester.range(
                of: #"static func (read|load|get|fetch|plaintext|secret|apiKey|keyData|currentAPIKey)\b"#,
                options: .regularExpression
            ),
            "Connection test must not add a plaintext read/load/get/fetch path"
        )
        XCTAssertFalse(tester.contains("AgentCredentialStore.authorize"))
        XCTAssertFalse(tester.contains("AppPrivacyLogger"))
        XCTAssertFalse(tester.contains("print("))
        XCTAssertTrue(tester.contains("Bearer \\(prepared.token)"))
        XCTAssertTrue(tester.contains("URLSession(configuration: .ephemeral)"))
        XCTAssertTrue(tester.contains("AgentModelCatalog.modelsURL"))

        let settingsSource = try agentSource("Finance/Agent/Bridge/AgentSettingsStore.swift")
        XCTAssertFalse(settingsSource.contains("var draft"))
        XCTAssertFalse(settingsSource.contains("apiKeyDraft"))
        XCTAssertFalse(settingsSource.contains("plaintext"))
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

    func testSettingsIdentifiersExistAndKeySheetPresentsFromAPIKeyRow() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let meView = try String(contentsOf: root.appendingPathComponent("Finance/Views/MeView.swift"), encoding: .utf8)
        let detail = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Views/SmartAnalysisSettingsView.swift"),
            encoding: .utf8
        )
        let sheet = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Views/AgentAPIKeySheetView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(meView.contains("identifier: \"smart-analysis\""))
        XCTAssertTrue(meView.contains("settings.group.\\(identifier)"))
        XCTAssertTrue(detail.contains("identifier: \"smart-analysis.api-key\""))
        XCTAssertTrue(detail.contains("identifier: \"smart-analysis.api-key.delete\""))
        XCTAssertTrue(detail.contains("apiKeySheet = AgentAPIKeySheetIdentity()"))
        XCTAssertTrue(detail.contains(".sheet(item:"))
        XCTAssertTrue(detail.contains(".id(identity.id)"))
        XCTAssertTrue(detail.contains("AgentAPIKeySheetIdentity"))
        XCTAssertFalse(meView.contains(".sheet("))
        XCTAssertTrue(sheet.contains("settings.sheet.smart-analysis.api-key"))
        XCTAssertTrue(sheet.contains("settings.label.smart-analysis.api-key.provider"))
        XCTAssertTrue(sheet.contains("settings.field.smart-analysis.api-key.draft"))
        XCTAssertTrue(sheet.contains("settings.button.smart-analysis.api-key.reveal"))
        XCTAssertTrue(sheet.contains("settings.button.smart-analysis.api-key.clear"))
        XCTAssertTrue(sheet.contains("settings.button.smart-analysis.api-key.test"))
        XCTAssertTrue(sheet.contains("settings.button.smart-analysis.api-key.save"))
        XCTAssertTrue(sheet.contains("settings.note.smart-analysis.api-key.sheet-footnote"))
        XCTAssertTrue(sheet.contains("settings.note.smart-analysis.api-key.save-failure"))
        XCTAssertTrue(sheet.contains("accessibilityLabel(Text(\"服务商\"))"))
        XCTAssertTrue(sheet.contains("accessibilityLabel(Text(\"API Key\"))"))
        XCTAssertTrue(sheet.contains("accessibilityLabel(Text(draft.isRevealed ? \"隐藏密钥\" : \"显示密钥\"))"))
        XCTAssertTrue(sheet.contains("accessibilityLabel(Text(\"清空\"))"))
        XCTAssertTrue(sheet.contains("accessibilityLabel(Text(title))"))
        XCTAssertTrue(sheet.contains("\"测试连接\""))
        XCTAssertTrue(sheet.contains("\"存入钥匙串\""))
        XCTAssertTrue(sheet.contains("Text(verbatim: mask)"))
        XCTAssertNil(sheet.range(of: #"draft\.draft\s*="#, options: .regularExpression))
        XCTAssertFalse(sheet.contains("URLSession"))
        XCTAssertFalse(sheet.contains("textContentType(.password)"))
        XCTAssertFalse(sheet.contains("AgentCredentialStore.authorize"))
        XCTAssertTrue(sheet.contains("draft.cancelTesting()"))
        let tester = try String(
            contentsOf: root.appendingPathComponent("Finance/Agent/Bridge/AgentConnectionTest.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(tester.contains("settings.status.smart-analysis.api-key.test"))
        XCTAssertTrue(tester.contains("settings.status.smart-analysis.api-key.test.in-progress"))
    }

    func testConnectionTestClassifierMapsStatusAndErrorsToCopy() {
        XCTAssertEqual(AgentConnectionTestClassifier.classify(httpStatus: 200).message, "连接成功")
        XCTAssertEqual(AgentConnectionTestClassifier.classify(httpStatus: 204).message, "连接成功")
        XCTAssertEqual(AgentConnectionTestClassifier.classify(httpStatus: 401).message, "测试连接失败：鉴权失败")
        XCTAssertEqual(AgentConnectionTestClassifier.classify(httpStatus: 403).message, "测试连接失败：鉴权失败")
        XCTAssertEqual(AgentConnectionTestClassifier.classify(httpStatus: 404).message, "测试连接失败：HTTP 404")
        XCTAssertEqual(AgentConnectionTestClassifier.classify(httpStatus: 500).message, "测试连接失败：HTTP 500")

        let url = URL(string: "https://example.invalid/models")!
        let http401 = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)
        XCTAssertEqual(
            AgentConnectionTestClassifier.classify(response: http401, error: nil).message,
            "测试连接失败：鉴权失败"
        )
        let http200 = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        XCTAssertEqual(AgentConnectionTestClassifier.classify(response: http200, error: nil).message, "连接成功")
        let http418 = HTTPURLResponse(url: url, statusCode: 418, httpVersion: nil, headerFields: nil)
        XCTAssertEqual(
            AgentConnectionTestClassifier.classify(response: http418, error: nil).message,
            "测试连接失败：HTTP 418"
        )

        let nonHTTP = URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
        XCTAssertEqual(
            AgentConnectionTestClassifier.classify(response: nonHTTP, error: nil).message,
            "测试连接失败：网络错误"
        )
        XCTAssertEqual(
            AgentConnectionTestClassifier.classify(response: nil, error: nil).message,
            "测试连接失败：网络错误"
        )
        XCTAssertEqual(
            AgentConnectionTestClassifier.classify(
                response: nil,
                error: URLError(.cannotConnectToHost)
            ).message,
            "测试连接失败：网络错误"
        )
        XCTAssertEqual(
            AgentConnectionTestClassifier.classify(
                response: http200,
                error: URLError(.notConnectedToInternet)
            ).message,
            "测试连接失败：网络错误"
        )
        XCTAssertEqual(AgentConnectionTestOutcome.success.message, "连接成功")
        XCTAssertEqual(AgentConnectionTestOutcome.authenticationFailure.message, "测试连接失败：鉴权失败")
        XCTAssertEqual(AgentConnectionTestOutcome.networkFailure.message, "测试连接失败：网络错误")
        XCTAssertEqual(AgentConnectionTestOutcome.serverFailure(status: 502).message, "测试连接失败：HTTP 502")
        XCTAssertEqual(AgentConnectionTestPresentation.inProgress.message, "测试中")
        XCTAssertEqual(
            AgentConnectionTestPresentation.inProgress.accessibilityIdentifier,
            "settings.status.smart-analysis.api-key.test.in-progress"
        )
        XCTAssertEqual(
            AgentConnectionTestPresentation.finished(.networkFailure).accessibilityIdentifier,
            "settings.status.smart-analysis.api-key.test"
        )
        XCTAssertEqual(
            AgentConnectionTestPresentation.finished(.networkFailure).accessibilityValue,
            "network"
        )
        XCTAssertEqual(
            AgentConnectionTestPresentation.finished(.authenticationFailure).accessibilityValue,
            "authentication"
        )
    }

    func testConnectionTestPrepareRejectsEmptyDraftAndInvalidEndpointWithoutHTTP() throws {
        XCTAssertEqual(
            prepareFailureMessage(draft: "", baseURL: "https://example.invalid", provider: .generic),
            "请先输入 API Key"
        )
        XCTAssertEqual(
            prepareFailureMessage(draft: "   ", baseURL: "https://example.invalid", provider: .generic),
            "请先输入 API Key"
        )
        XCTAssertEqual(
            prepareFailureMessage(draft: "sk-draft", baseURL: "", provider: .generic),
            "请先填写 HTTPS 基址"
        )
        XCTAssertEqual(
            prepareFailureMessage(draft: "sk-draft", baseURL: "", provider: .claude),
            "请先填写 HTTPS 基址"
        )
        XCTAssertEqual(
            prepareFailureMessage(draft: "sk-draft", baseURL: "http://example.invalid", provider: .generic),
            "仅允许 HTTPS，已拒绝 HTTP"
        )
        XCTAssertEqual(
            prepareFailureMessage(draft: "sk-draft", baseURL: "ftp://example.invalid", provider: .generic),
            "仅允许 HTTPS"
        )

        let prepared = try XCTUnwrap(
            prepareSuccess(draft: "  sk-draft-token  ", baseURL: "https://127.0.0.1:1", provider: .generic)
        )
        XCTAssertEqual(prepared.token, "sk-draft-token")
        XCTAssertEqual(prepared.url.absoluteString, "https://127.0.0.1:1/models")
        XCTAssertEqual(prepared.url.scheme, "https")
        XCTAssertEqual(prepared.url.path, "/models")
    }

    func testConnectionTesterMapsClosedLocalPortToNetworkCopy() async {
        let prepared = AgentConnectionTestPreparedRequest(
            url: URL(string: "https://127.0.0.1:1/models")!,
            token: "sk-closed-port"
        )
        let outcome = await AgentConnectionTester.perform(prepared)
        XCTAssertEqual(outcome.message, "测试连接失败：网络错误")
    }

    func testCancelTestingClearsInProgressAndPreflightDoesNotLeaveTesting() async {
        let model = AgentAPIKeyDraftModel()
        model.testPresentation = .inProgress
        model.cancelTesting()
        XCTAssertEqual(model.testPresentation, .idle)
        XCTAssertFalse(model.isTesting)

        model.draft = "sk-preflight"
        await model.testConnection(baseURL: "", provider: .generic)
        XCTAssertEqual(model.testPresentation.message, "请先填写 HTTPS 基址")
        XCTAssertFalse(model.isTesting)
    }

    func testEmptyDraftDisablesSave() {
        XCTAssertFalse(AgentAPIKeyDraft.canSave(""))
        XCTAssertFalse(AgentAPIKeyDraft.canSave("   "))
        XCTAssertFalse(AgentAPIKeyDraft.canSave("\n\t"))
        XCTAssertTrue(AgentAPIKeyDraft.canSave("sk-x"))
        XCTAssertTrue(AgentAPIKeyDraft.canSave("  sk-x  "))
        XCTAssertFalse(AgentAPIKeyDraft.canSave("sk-x", isTesting: true))

        let model = AgentAPIKeyDraftModel()
        XCTAssertEqual(model.draft, "")
        XCTAssertFalse(model.isRevealed)
        XCTAssertFalse(model.canSave)
        XCTAssertFalse(model.canTest)
        model.draft = "  sk-x  "
        XCTAssertTrue(model.canSave)
        model.draft = "\n"
        XCTAssertFalse(model.canSave)
    }

    func testClearDraftEmptiesTextAndDisablesActionsWhileKeepingReveal() {
        let model = AgentAPIKeyDraftModel()
        model.draft = "sk-clear-me"
        model.isRevealed = true
        model.testPresentation = .finished(.success)
        XCTAssertTrue(model.canSave)
        XCTAssertTrue(model.canTest)

        model.clearDraft()
        XCTAssertEqual(model.draft, "")
        XCTAssertFalse(model.canSave)
        XCTAssertFalse(model.canTest)
        XCTAssertTrue(model.isRevealed)
        XCTAssertEqual(model.testPresentation, .idle)
    }

    func testSuccessfulSaveAPIKeyRefreshesMask() {
        let keys = snapshotPersistedKeys()
        defer { restorePersistedKeys(keys) }
        clearPersistedKeys()

        let store = AgentSettingsStore()
        XCTAssertFalse(store.credentialStatus.exists)

        let secret = "sk-save-\(UUID().uuidString)"
        XCTAssertTrue(store.saveAPIKey(secret))
        XCTAssertTrue(store.credentialStatus.exists)
        XCTAssertEqual(store.credentialStatus.mask, MaskSecret.mask(secret))
        XCTAssertEqual(store.credentialStatus.displayValue, MaskSecret.mask(secret))
        XCTAssertNil(store.apiKeySaveFailure)
        XCTAssertEqual(store.coreSettings().provider.apiKey, "")

        let replacement = "sk-save-next-\(UUID().uuidString)"
        XCTAssertTrue(store.saveAPIKey(replacement))
        XCTAssertEqual(store.credentialStatus.mask, MaskSecret.mask(replacement))
        XCTAssertNotEqual(store.credentialStatus.mask, MaskSecret.mask(secret))

        XCTAssertFalse(store.saveAPIKey("   "))
        XCTAssertEqual(store.apiKeySaveFailure, "保存 API Key 失败")
        XCTAssertEqual(store.credentialStatus.mask, MaskSecret.mask(replacement))
    }

    func testReopeningSheetDoesNotInheritPreviousDraftOrRevealState() {
        let first = AgentAPIKeyDraftModel()
        first.draft = "sk-previous-presentation"
        first.isRevealed = true
        first.testPresentation = .finished(.success)
        XCTAssertTrue(first.canSave)

        let second = AgentAPIKeyDraftModel()
        XCTAssertEqual(second.draft, "")
        XCTAssertFalse(second.isRevealed)
        XCTAssertEqual(second.testPresentation, .idle)
        XCTAssertFalse(second.isTesting)
        XCTAssertFalse(second.canSave)
        XCTAssertNotEqual(first.id, second.id)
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
        try agentSource("Finance/Agent/Bridge/AgentCredentialStore.swift")
    }

    private func agentSource(_ relative: String) throws -> String {
        try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent(relative),
            encoding: .utf8
        )
    }

    private func prepareFailureMessage(
        draft: String,
        baseURL: String,
        provider: ProviderKind
    ) -> String? {
        switch AgentConnectionTestRequest.prepare(draft: draft, baseURL: baseURL, provider: provider) {
        case .success:
            return nil
        case .failure(let outcome):
            return outcome.message
        }
    }

    private func prepareSuccess(
        draft: String,
        baseURL: String,
        provider: ProviderKind
    ) -> AgentConnectionTestPreparedRequest? {
        switch AgentConnectionTestRequest.prepare(draft: draft, baseURL: baseURL, provider: provider) {
        case .success(let prepared):
            return prepared
        case .failure:
            return nil
        }
    }
}
