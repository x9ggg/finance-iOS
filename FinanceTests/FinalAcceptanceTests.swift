import Foundation
import XCTest
@testable import Finance

// MARK: - Seams under test (Ticket 10)
// 1. LoadPresentationState — unified loading/cached/fresh/delayed/stale/offline/unsupported/failed
// 2. Production gate — UITest hooks, fixtures, and fixture providers are DEBUG-only
// 3. View boundary — Views/Components do not construct provider URLs or parse payloads
// 4. Performance budgets — documented router attempt / total timeouts
// 5. Test separation — live network scheme is opt-in and separate from Finance
// 6. Product capability matrix + architecture docs — final acceptance artifacts exist and are non-empty

final class LoadPresentationStateTests: XCTestCase {
    func testMapsAllRequiredUserFacingStates() {
        XCTAssertEqual(
            LoadPresentationState.resolve(hasValue: false, isLoading: true, observation: nil, error: nil),
            .loading
        )

        let fresh = SourceObservation.make(
            source: .tencent,
            observedAt: Date(),
            receivedAt: Date(),
            delay: .bestEffort,
            market: .sh,
            connectivity: .online
        )
        XCTAssertEqual(
            LoadPresentationState.resolve(hasValue: true, isLoading: false, observation: fresh, error: nil),
            .fresh
        )

        let delayed = SourceObservation.make(
            source: .yahoo,
            observedAt: Date(),
            receivedAt: Date(),
            delay: .delayed(minutes: 15),
            market: .us,
            connectivity: .online
        )
        XCTAssertEqual(
            LoadPresentationState.resolve(hasValue: true, isLoading: false, observation: delayed, error: nil),
            .delayed
        )

        let staleObs = SourceObservation(
            source: .tencent,
            market: .sh,
            observedAt: Date().addingTimeInterval(-120),
            receivedAt: Date(),
            delay: .bestEffort,
            freshness: .stale,
            marketStatus: .open,
            connectivity: .online
        )
        XCTAssertEqual(
            LoadPresentationState.resolve(hasValue: true, isLoading: false, observation: staleObs, error: nil),
            .stale
        )

        let cached = SourceObservation.make(
            source: .eastmoney,
            observedAt: Date().addingTimeInterval(-60),
            receivedAt: Date().addingTimeInterval(-60),
            delay: .bestEffort,
            market: .sh,
            connectivity: .staleCache
        )
        XCTAssertEqual(
            LoadPresentationState.resolve(hasValue: true, isLoading: false, observation: cached, error: nil),
            .cached
        )

        let offline = SourceObservation.make(
            source: .tencent,
            observedAt: Date().addingTimeInterval(-600),
            receivedAt: Date().addingTimeInterval(-600),
            delay: .bestEffort,
            market: .sh,
            connectivity: .offlineCache
        )
        XCTAssertEqual(
            LoadPresentationState.resolve(hasValue: true, isLoading: false, observation: offline, error: nil),
            .offline
        )

        XCTAssertEqual(
            LoadPresentationState.resolve(
                hasValue: false,
                isLoading: false,
                observation: nil,
                error: DataSourceError.unsupported(capability: "五档", provider: "Yahoo")
            ),
            .unsupported
        )

        XCTAssertEqual(
            LoadPresentationState.resolve(
                hasValue: false,
                isLoading: false,
                observation: nil,
                error: DataSourceError.network(URLError(.notConnectedToInternet))
            ),
            .failed
        )
    }

    func testKeepsCachedValueWhenRefreshFails() {
        let cached = SourceObservation.make(
            source: .tencent,
            observedAt: Date().addingTimeInterval(-90),
            receivedAt: Date().addingTimeInterval(-90),
            delay: .bestEffort,
            market: .sh,
            connectivity: .staleCache
        )
        XCTAssertEqual(
            LoadPresentationState.resolve(
                hasValue: true,
                isLoading: false,
                observation: cached,
                error: DataSourceError.timeout(provider: "腾讯财经")
            ),
            .cached
        )
    }
}

final class ProductionReleaseGateTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testUITestLaunchHooksAreDebugGated() throws {
        let appSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/App/FinanceApp.swift"),
            encoding: .utf8
        )
        // Detail/page jump hooks must live inside DEBUG so Release builds cannot be steered to fixture paths.
        XCTAssertTrue(appSource.contains("#if DEBUG"), "FinanceApp must use DEBUG gates for UITest hooks")
        let unguardedDetail = unguardedEnvironmentLookup(in: appSource, key: "UITEST_DETAIL")
        let unguardedPage = unguardedEnvironmentLookup(in: appSource, key: "UITEST_PAGE")
        XCTAssertFalse(unguardedDetail, "UITEST_DETAIL must not be readable outside DEBUG")
        XCTAssertFalse(unguardedPage, "UITEST_PAGE must not be readable outside DEBUG")

        let detailSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Views/StockDetailView.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(
            unguardedEnvironmentLookup(in: detailSource, key: "UITEST_CHART"),
            "UITEST_CHART must not be readable outside DEBUG"
        )

        let agentSources = try swiftFiles(in: repoRoot.appendingPathComponent("Finance/Agent"))
            + [repoRoot.appendingPathComponent("Finance/App/FinanceApp.swift")]
        var sawAgentFixture = false
        for file in agentSources {
            let text = try String(contentsOf: file, encoding: .utf8)
            guard text.contains("UITEST_AGENT_FIXTURES") else { continue }
            sawAgentFixture = true
            XCTAssertFalse(
                unguardedEnvironmentLookup(in: text, key: "UITEST_AGENT_FIXTURES"),
                "UITEST_AGENT_FIXTURES must not be readable outside DEBUG in \(file.lastPathComponent)"
            )
        }
        XCTAssertTrue(sawAgentFixture, "UITEST_AGENT_FIXTURES must exist as a DEBUG-only Agent fixture switch")
    }

    func testUITestFixtureProviderIsDebugOnly() throws {
        let fixtureProvider = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/DataSources/UITestMarketProvider.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(fixtureProvider.contains("#if DEBUG"))
        XCTAssertTrue(fixtureProvider.contains("struct UITestMarketProvider"))

        let settings = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Services/AppSettings.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(settings.contains("#if DEBUG"))
        XCTAssertTrue(settings.contains("UITEST_MARKET_FIXTURES"))
        // The fixture branch must not exist outside DEBUG blocks.
        let outsideDebug = settings
            .components(separatedBy: "#if DEBUG")
            .dropFirst()
            .map { part -> String in
                if let end = part.range(of: "#endif") {
                    return String(part[end.upperBound...])
                }
                return ""
            }
            .joined()
        XCTAssertFalse(outsideDebug.contains("UITestMarketProvider"))
        XCTAssertFalse(outsideDebug.contains("UITEST_MARKET_FIXTURES"))
    }

    func testViewsDoNotConstructProviderURLsOrParsePayloads() throws {
        let viewDirs = ["Finance/Views", "Finance/Components"]
        for relative in viewDirs {
            let dir = repoRoot.appendingPathComponent(relative)
            let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "swift" }
            for file in files {
                let text = try String(contentsOf: file, encoding: .utf8)
                XCTAssertFalse(
                    text.contains("HTTPClient.get"),
                    "\(file.lastPathComponent) must not call HTTPClient directly"
                )
                XCTAssertFalse(
                    text.contains("URLSession.shared"),
                    "\(file.lastPathComponent) must not open URLSession directly"
                )
                // Provider hosts must stay inside adapters.
                for host in ["push2delay.eastmoney.com", "qt.gtimg.cn", "query1.finance.yahoo.com", "hq.sinajs.cn"] {
                    XCTAssertFalse(
                        text.contains(host),
                        "\(file.lastPathComponent) must not embed provider host \(host)"
                    )
                }
            }
        }
    }

    func testViewsUseRepositoryBoundaryAndPresentationState() throws {
        let shared = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Components/SharedViews.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(shared.contains("LoadPresentationState"))
        XCTAssertTrue(shared.contains("load.state."))

        let home = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Views/HomeView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(home.contains("settings.repository"))
        XCTAssertFalse(home.contains("settings.provider"))
    }

    func testAgentViewsDoNotConstructTransportClientOrBypassRepository() throws {
        let files = try swiftFiles(in: repoRoot.appendingPathComponent("Finance/Agent/Views"))
        XCTAssertFalse(files.isEmpty, "Finance/Agent/Views must exist for the architecture gate")
        let forbidden = [
            "LLMClient(",
            "LLMClient()",
            "/chat/completions",
            "api.openai.com",
            "api.anthropic.com",
            "api.deepseek.com",
            "EastmoneyProvider(",
            "TencentProvider(",
            "YahooFinanceProvider(",
            "HTTPClient.get",
            "URLSession.shared",
        ]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for token in forbidden {
                XCTAssertFalse(
                    text.contains(token),
                    "\(file.lastPathComponent) must not contain \(token)"
                )
            }
        }
    }

    func testAgentControlsExposeStableAccessibilityIdentifiers() throws {
        let required: [(String, [String])] = [
            ("Finance/Agent/Views/AgentEntryCapsule.swift", [
                "accessibilityLabel(Text(\"智能分析\"))",
                "accessibilityIdentifier(identifier)",
            ]),
            ("Finance/Agent/Views/AgentCodeInputView.swift", [
                "agent.keypad.digit.",
                "agent.keypad.clear",
                "agent.keypad.backspace",
                "agent.code.search",
                "agent.code.page",
            ]),
            ("Finance/Agent/Views/AgentAPIKeySheetView.swift", [
                "settings.sheet.smart-analysis.api-key",
                "settings.field.smart-analysis.api-key.draft",
                "settings.button.smart-analysis.api-key.reveal",
                "settings.button.smart-analysis.api-key.clear",
                "settings.button.smart-analysis.api-key.test",
                "settings.button.smart-analysis.api-key.save",
            ]),
            ("Finance/Agent/Views/AgentOutboundConfirmationView.swift", [
                "agent.confirm.page",
                "agent.confirm.view-payload",
                "agent.confirm.payload",
                "agent.confirm.accept",
                "agent.confirm.sent",
                "agent.confirm.not-sent",
            ]),
            ("Finance/Agent/Views/AgentFollowUpBar.swift", [
                "agent.followup.input",
                "agent.followup.send",
                "accessibilityIdentifier(item.accessibilityIdentifier)",
            ]),
            ("Finance/Agent/Views/AgentBasisDisclosureView.swift", [
                "agent.basis.disclosure",
            ]),
        ]
        for (relative, tokens) in required {
            let text = try String(
                contentsOf: repoRoot.appendingPathComponent(relative),
                encoding: .utf8
            )
            for token in tokens {
                XCTAssertTrue(
                    text.contains(token),
                    "\(relative) must keep accessibility token \(token)"
                )
            }
        }
    }

    func testAgentBridgeKeepsPresentationAndLocalizationInViews() throws {
        let bridgeFiles = try swiftFiles(
            in: repoRoot.appendingPathComponent("Finance/Agent/Bridge")
        )
        let presentationTokens = [
            "import SwiftUI", "LocalizedStringKey", "String(localized:",
            "DesignTokens.", "accessibilityLabel",
        ]
        for file in bridgeFiles {
            let text = try String(contentsOf: file, encoding: .utf8)
            for token in presentationTokens {
                XCTAssertFalse(text.contains(token), "\(file.lastPathComponent) must not contain \(token)")
            }
        }

        let viewFiles = try swiftFiles(in: repoRoot.appendingPathComponent("Finance/Agent/Views"))
        let views = try viewFiles.map {
            try String(contentsOf: $0, encoding: .utf8)
        }.joined(separator: "\n")
        for marker in [
            "AgentBasisPresentation", "AgentNoPlanPresentation",
            "AgentReferencePlanCopy", "AgentFollowUpPresentation", "semanticText",
        ] {
            XCTAssertTrue(views.contains(marker), "Views must own presentation marker \(marker)")
        }
    }

    func testAgentConversationQualityDiagnosticsLocalizeThroughInjectedLocales() throws {
        // Behavior replacement for the retired conversation View-source
        // markers: the quality-diagnostic chrome must localize through the
        // injected locale rather than any hardcoded string.
        let english = Locale(identifier: "en")
        let chinese = Locale(identifier: "zh-Hans")

        XCTAssertEqual(
            AgentDataQualityPresentation.issue(.emptyBars, locale: english),
            "No candles were received"
        )
        XCTAssertNotEqual(
            AgentDataQualityPresentation.issue(.emptyBars, locale: english),
            AgentDataQualityPresentation.issue(.emptyBars, locale: chinese)
        )
        let label = AgentDataQualityPresentation.accessibilityLabel(
            AgentKlineQualityDiagnostics.none,
            locale: english
        )
        XCTAssertTrue(label.hasPrefix("Data quality diagnostics: "), label)
        XCTAssertTrue(
            label.contains(AgentDataQualityPresentation.continuation(closedBarCount: 0, locale: english)),
            label
        )
        XCTAssertEqual(AgentViewsSemanticLocalizer.marketDisplayName(.sh, locale: english), "SH")
        XCTAssertEqual(AgentViewsSemanticLocalizer.marketDisplayName(.hk, locale: chinese), "港")

        // Chrome of views outside this refactor keeps its source-marker gate.
        let codeInput = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/AgentCodeInputView.swift"),
            encoding: .utf8
        )
        for marker in [
            "@Environment(\\.locale)",
            "AgentViewsSemanticLocalizer.marketDisplayName",
            "Text(verbatim:",
        ] {
            XCTAssertTrue(codeInput.contains(marker), "code input missing locale-aware market marker \(marker)")
        }
        XCTAssertEqual(AgentMessageAccessibility.user("你好", locale: chinese), "用户消息：你好")
        XCTAssertEqual(AgentMessageAccessibility.assistant("收到", locale: chinese), "AI 回复：收到")
        let followUp = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/AgentFollowUpBar.swift"),
            encoding: .utf8
        )
        for marker in [
            "inputAccessibilityLabel",
            "sendAccessibilityValue", "Text(verbatim: turn.assistantText)",
        ] {
            XCTAssertTrue(followUp.contains(marker), "follow-up chrome missing \(marker)")
        }
    }

    func testAgentAnalysisFlowExposesAccessibleLongFormSurface() throws {
        XCTAssertEqual(AgentKlineQualityDiagnostics.minimumModelClosedBarCount, 20)
        XCTAssertEqual(AgentBasisCaliber.structureWindowBars, 40)
        XCTAssertEqual(AgentBasisKnownDefectField.allCases, [.pullbackFromRecentExtreme])

        let followUpBar = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/AgentFollowUpBar.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            followUpBar.contains("AgentMessageAccessibility.assistant(streamingText, locale: locale)"),
            "Streamed assistant text must use the locale-aware assistant accessibility call"
        )

        let summary = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/AgentDeterministicSummaryView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            summary.contains("accessibilityValue(Text(verbatim: metricDisplay(metric, locale: locale)))")
                || summary.contains("accessibilityValue(Text(verbatim: metricDisplay(metric)))")
        )
        let tagPresentation = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/Presentation/AgentFeatureTagPresentation.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(summary.contains("agent.summary.feature-tags"))
        XCTAssertTrue(tagPresentation.contains("UpDownColor.for_"), "Feature tag colors must use the configured direction convention")
    }

    func testFixturesLiveOnlyInTestTarget() throws {
        let appTree = repoRoot.appendingPathComponent("Finance")
        let enumerator = FileManager.default.enumerator(at: appTree, includingPropertiesForKeys: nil)!
        while let url = enumerator.nextObject() as? URL {
            if url.pathExtension == "json" || url.lastPathComponent.hasSuffix("-quote.txt") {
                XCTFail("Production tree must not ship test fixtures: \(url.path)")
            }
        }
        let fixtures = repoRoot.appendingPathComponent("FinanceTests/Fixtures")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixtures.path))
    }

    // MARK: - Architecture gates (not behavior tests)

    func testPresentationLayerUsesOnlyDesignTokensForDirectionAndLiteralColors() throws {
        let forbiddenPatterns = [
            #"\bColor\.(red|green)\b"#,
            #"\.(?:foregroundStyle|foregroundColor|tint|fill|stroke)\(\s*\.(red|green)\s*\)"#,
            #"U?IColor\s*\(\s*red\s*:|Color\s*\(\s*red\s*:"#,
            #"#[0-9A-Fa-f]{3,8}\b"#,
        ]

        for file in try presentationSourceFiles() where file.lastPathComponent != "DesignSystem.swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for pattern in forbiddenPatterns {
                let regex = try NSRegularExpression(pattern: pattern)
                XCTAssertNil(
                    regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                    "\(file.lastPathComponent) bypasses DesignTokens or UpDownColor: \(pattern)"
                )
            }
        }
    }

    func testRetiredPresentationRoutesHaveNoRemainingReferences() throws {
        // Data-layer contracts remain deliberately intact. This guards every
        // retired presentation route and control, while allowing the internal
        // default K-line adjustment used to request the retained chart contract.
        let retiredRouteFragments = [
            "AHComparisonView",
            "ahComparison(",
            "\"ah\"",
            "HSGTSummaryView",
            ".hsgtSummary(",
            "market-stats.hsgt",
            "F10FinancialView",
            "F10ShareholdersView",
            "F10DividendsView",
            "\"Financials\"",
            "\"Shareholders\"",
            "\"Dividends\"",
            "detail.chart.adjustment",
            "detail.chart.main-indicator",
            "detail.chart.sub-indicator",
        ]

        let files = try presentationSourceFiles() + swiftFiles(in: repoRoot.appendingPathComponent("FinanceUITests"))
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for fragment in retiredRouteFragments {
                XCTAssertFalse(
                    source.contains(fragment),
                    "Retired presentation route '\(fragment)' remains in \(file.lastPathComponent)"
                )
            }
        }
    }

    func testAppRootLocksDynamicTypeSizeAndOnlyAgentConversationUnlocksIt() throws {
        let appSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/App/FinanceApp.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            appSource.contains(".dynamicTypeSize(.medium)"),
            "FinanceApp must apply the fixed dynamic type size at the application root"
        )

        let agentConversation = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/AgentConversationView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            agentConversation.contains(".dynamicTypeSize("),
            "AgentConversationView is the designated long-form surface that unlocks Dynamic Type"
        )

        let lockedDirs = ["Finance/Views", "Finance/Components"]
        for dir in lockedDirs {
            for file in try swiftFiles(in: repoRoot.appendingPathComponent(dir)) {
                let source = try String(contentsOf: file, encoding: .utf8)
                XCTAssertFalse(
                    source.contains(".dynamicTypeSize("),
                    "\(file.lastPathComponent) must not override root .dynamicTypeSize(.medium)"
                )
            }
        }
    }

    func testLayerIsolationAndRedactedLoggingInvariants() throws {
        for dir in ["Finance/Models", "Finance/DataSources", "Finance/Services"] {
            let agentRegex = try NSRegularExpression(pattern: #"\bAgent[A-Z][A-Za-z0-9_]*"#)
            for file in try swiftFiles(in: repoRoot.appendingPathComponent(dir)) {
                let source = try String(contentsOf: file, encoding: .utf8)
                XCTAssertNil(
                    agentRegex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                    "\(file.lastPathComponent) couples core data/services layer to Finance/Agent"
                )
            }
        }

        let paperRegex = try NSRegularExpression(
            pattern: #"\b(PaperTradingAccount|PaperTradingView|PaperOrder|PaperPosition|PaperFill)\b"#
        )
        for file in try swiftFiles(in: repoRoot.appendingPathComponent("Finance/Agent")) {
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertNil(
                paperRegex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                "\(file.lastPathComponent) couples Finance/Agent reference plans to PaperTrading"
            )
        }

        let logRegex = try NSRegularExpression(pattern: #"\bprint\s*\(|\bLogger\s*\("#)
        for file in try swiftFiles(in: repoRoot.appendingPathComponent("Finance")) {
            if file.path.contains("/Finance/Agent/Core/") || file.lastPathComponent == "PrivacyDiagnostics.swift" {
                continue
            }
            let codeOnly = try String(contentsOf: file, encoding: .utf8)
                .components(separatedBy: .newlines)
                .map { $0.components(separatedBy: "//").first ?? "" }
                .joined(separator: "\n")
            XCTAssertNil(
                logRegex.firstMatch(in: codeOnly, range: NSRange(codeOnly.startIndex..., in: codeOnly)),
                "\(file.lastPathComponent) must log exclusively through AppPrivacyLogger"
            )
        }
    }

    func testStringCatalogCoversEveryTranslatableEntryInEnglish() throws {
        let catalogURL = repoRoot.appendingPathComponent("Finance/Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["sourceLanguage"] as? String, "zh-Hans")
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        XCTAssertGreaterThan(strings.count, 900)

        for (key, entry) in strings {
            if key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if (entry["shouldTranslate"] as? Bool) == false { continue }
            let localizations = entry["localizations"] as? [String: Any]
            let en = localizations?["en"] as? [String: Any]
            let unit = en?["stringUnit"] as? [String: Any]
            let value = (unit?["value"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            XCTAssertFalse(value.isEmpty, "Missing English localization for key: \(key)")
        }
    }

    private func unguardedEnvironmentLookup(in source: String, key: String) -> Bool {
        // Split on DEBUG regions and scan non-DEBUG text for the env key.
        var remainder = source
        var outside = ""
        while let start = remainder.range(of: "#if DEBUG") {
            outside += remainder[..<start.lowerBound]
            remainder = String(remainder[start.upperBound...])
            if let end = remainder.range(of: "#endif") {
                remainder = String(remainder[end.upperBound...])
            } else {
                remainder = ""
            }
        }
        outside += remainder
        return outside.contains("\"\(key)\"")
    }

    private func presentationSourceFiles() throws -> [URL] {
        try ["Finance/App", "Finance/Views", "Finance/Components", "Finance/Agent/Views"]
            .flatMap { try swiftFiles(in: repoRoot.appendingPathComponent($0)) }
    }

    private func swiftFiles(in directory: URL) throws -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }
}

final class ArchitectureAndBudgetAcceptanceTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testRouterBudgetsMatchPerformanceSpec() throws {
        let router = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/DataSources/MarketSnapshotRouter.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(router.contains("totalTimeout: TimeInterval = 6") || router.contains("totalTimeout = 6"))
        let resilient = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/DataSources/ResilientMarketDataProvider.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(resilient.contains("AsyncDeadline.run(seconds: 2") || resilient.contains("seconds: 2"))
    }

    func testLiveNetworkSchemeIsSeparatedFromDefaultFinanceScheme() throws {
        let liveScheme = repoRoot.appendingPathComponent("Finance.xcodeproj/xcshareddata/xcschemes/FinanceLiveTests.xcscheme")
        let financeScheme = repoRoot.appendingPathComponent("Finance.xcodeproj/xcshareddata/xcschemes/Finance.xcscheme")
        XCTAssertTrue(FileManager.default.fileExists(atPath: liveScheme.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: financeScheme.path))

        let live = try String(contentsOf: liveScheme, encoding: .utf8)
        let finance = try String(contentsOf: financeScheme, encoding: .utf8)
        // Opt-in live scheme enables public-network tests via env; default Finance scheme must not.
        XCTAssertTrue(live.contains("RUN_LIVE_PROVIDER_TESTS"))
        XCTAssertFalse(
            finance.contains("RUN_LIVE_PROVIDER_TESTS"),
            "Default Finance scheme must not enable live public-network provider tests"
        )
    }

    func testFrozenCoreManifestAndLicenseArtifactsExist() throws {
        for relative in [
            "README.md",
            "LICENSE",
            "NOTICE",
            "Scripts/core_freeze.sha256",
            "Scripts/lint_architecture.sh",
        ] {
            let url = repoRoot.appendingPathComponent(relative)
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, relative)
        }

        let manifestLines = try String(
            contentsOf: repoRoot.appendingPathComponent("Scripts/core_freeze.sha256"),
            encoding: .utf8
        )
        .components(separatedBy: .newlines)
        .filter { !$0.isEmpty }
        XCTAssertEqual(manifestLines.count, 83, "Expected 32 frozen Core Swift files + 51 prompt files")
    }

    @MainActor
    func testAppSettingsExposesRepositoryBoundary() {
        let settings = AppSettings()
        XCTAssertFalse(settings.repository.name.isEmpty)
        XCTAssertEqual(AppLayout.maximumColumnWidth, 720)
    }
}
