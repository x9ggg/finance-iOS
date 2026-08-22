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
            // The conversation page is a pure presentation of the analysis
            // session; these are the only source-level guarantees it still
            // owns — chrome and accessibility identifiers. Behavior is
            // asserted against the session, not the View source.
            ("Finance/Agent/Views/AgentConversationView.swift", [
                ".dynamicTypeSize(.xSmall ... .accessibility5)",
                "agent.conversation.page",
                "agent.summary.quality-diagnostic",
                "agent.conversation.diagnosis",
                "agent.conversation.stream",
                "agent.conversation.blocked",
                "agent.conversation.conclusion",
                "AgentAnalysisResultCard(model:",
                "agent.rewrite.list",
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

        let viewFiles = [
            "Finance/Agent/Views/AgentBasisDisclosureView.swift",
            "Finance/Agent/Views/AgentNoPlanCard.swift",
            "Finance/Agent/Views/AgentFollowUpBar.swift",
        ]
        let views = try viewFiles.map {
            try String(contentsOf: repoRoot.appendingPathComponent($0), encoding: .utf8)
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
        let followUp = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/Agent/Views/AgentFollowUpBar.swift"),
            encoding: .utf8
        )
        for marker in [
            "用户消息：%@", "AI 回复：%@", "inputAccessibilityLabel",
            "sendAccessibilityValue", "Text(verbatim: turn.assistantText)",
        ] {
            XCTAssertTrue(followUp.contains(marker), "follow-up chrome missing \(marker)")
        }
    }

    func testAgentAnalysisFlowDocumentsAndExposesAccessibleLongFormSurface() throws {
        let context = try String(
            contentsOf: repoRoot.appendingPathComponent("CONTEXT.md"),
            encoding: .utf8
        )
        for marker in [
            "数据质量诊断", "阶段一闸门", "阶段二安全闸门", "新的模型费用",
            "空数据、无可用已收盘 K 线、解析/解码失败和网络/传输失败均是技术失败",
        ] {
            XCTAssertTrue(context.contains(marker), "CONTEXT.md must distinguish (marker)")
        }

        let architecture = try String(
            contentsOf: repoRoot.appendingPathComponent("docs/ARCHITECTURE.md"),
            encoding: .utf8
        )
        for marker in ["20 根模型前提", "短时行情缓存", "跨页面分析结果", "Dynamic Type", "VoiceOver"] {
            XCTAssertTrue(architecture.contains(marker), "ARCHITECTURE.md missing Agent boundary (marker)")
        }

        // The behavioral guarantees this test used to assert by reading the
        // conversation View's source are now owned by the analysis-page
        // session and asserted there: the stage-two JSON contract is never
        // exposed as transcript text (only a liveness flag plus a structured
        // result card) — see FinanceAgentAnalysisPageSessionTests.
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
        XCTAssertTrue(summary.contains("agent.summary.feature-tags"))
        XCTAssertTrue(summary.contains("UpDownColor.for_"), "Feature tag colors must use the configured direction convention")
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
            #"(?<![A-Za-z0-9_])\.(red|green)(?![A-Za-z0-9_])"#,
            #"Color\s*\(\s*red\s*:"#,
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

    func testAppRootLocksDynamicTypeSizeForDenseQuoteLayout() throws {
        let appSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Finance/App/FinanceApp.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            appSource.contains(".dynamicTypeSize(.medium)"),
            "FinanceApp must apply the fixed dynamic type size at the application root"
        )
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
        try ["Finance/App", "Finance/Views", "Finance/Components"]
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

    func testArchitectureAndAcceptanceDocsExist() throws {
        for relative in [
            "docs/ARCHITECTURE.md",
            "docs/ACCEPTANCE.md",
            "docs/CAPABILITY_MATRIX.md",
            "docs/DATA_SOURCES.md",
            "docs/PRIVACY.md",
            "README.md",
            "CONTEXT.md",
        ] {
            let url = repoRoot.appendingPathComponent(relative)
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, relative)
        }

        let architecture = try String(
            contentsOf: repoRoot.appendingPathComponent("docs/ARCHITECTURE.md"),
            encoding: .utf8
        )
        for marker in ["Router", "Repository", "Provider", "View", "Cache", "DEBUG"] {
            XCTAssertTrue(architecture.contains(marker), "ARCHITECTURE.md missing \(marker)")
        }
    }

    func testProductCapabilityMatrixUsesAllowedStatusesOnly() throws {
        let matrix = try String(
            contentsOf: repoRoot.appendingPathComponent("docs/CAPABILITY_MATRIX.md"),
            encoding: .utf8
        )
        // Every capability row uses one of the product status values.
        let allowed = ["完成", "部分", "无源", "待验证", "按新版设计下线", "移除"]
        let lines = matrix.components(separatedBy: .newlines).filter { $0.hasPrefix("|") && $0.contains("|") }
        var statusCells = 0
        for line in lines {
            let cells = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count >= 3 else { continue }
            let status = cells[cells.count - 2] // trailing empty cell after final |
            // Skip header / separator rows.
            if status == "状态" || status == "当前状态" || status.hasPrefix("---") || status.isEmpty { continue }
            // Some rows use "部分 / 无源"
            let tokens = status.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            XCTAssertFalse(tokens.isEmpty, "Empty status cell in: \(line)")
            for token in tokens {
                XCTAssertTrue(allowed.contains(token), "Unexpected matrix status '\(token)' in: \(line)")
            }
            statusCells += 1
        }
        XCTAssertGreaterThan(statusCells, 20, "Capability matrix should retain the product inventory")
    }

    @MainActor
    func testAppSettingsExposesRepositoryBoundary() {
        let settings = AppSettings()
        // Repository and provider must be the same unified CachedDataProvider boundary.
        let repositoryName = settings.repository.name
        let providerName = settings.provider.name
        XCTAssertEqual(repositoryName, providerName)
        XCTAssertFalse(repositoryName.isEmpty)
    }

    func testAgentGlossaryAndKnownCostsAreDocumented() throws {
        let glossary = try String(
            contentsOf: repoRoot.appendingPathComponent("CONTEXT.md"),
            encoding: .utf8
        )
        for term in ["阶段一", "阶段二", "闸门", "No-Plan", "程序权威", "逐棒几何", "参考计划"] {
            XCTAssertTrue(glossary.contains(term), "CONTEXT.md must define \(term)")
        }

        let architecture = try String(
            contentsOf: repoRoot.appendingPathComponent("docs/ARCHITECTURE.md"),
            encoding: .utf8
        )
        XCTAssertTrue(architecture.contains("Finance/Agent/Core"))
        XCTAssertTrue(architecture.contains("Bridge"))
        XCTAssertTrue(architecture.contains("pullback"))
        XCTAssertTrue(architecture.contains("自最近极点回撤"))
        XCTAssertTrue(architecture.contains("最旧"))
        XCTAssertTrue(architecture.contains("LLMClient"))

        let privacy = try String(
            contentsOf: repoRoot.appendingPathComponent("docs/PRIVACY.md"),
            encoding: .utf8
        )
        XCTAssertTrue(privacy.contains("不会发送"))
        XCTAssertTrue(privacy.contains("钥匙串"))
        XCTAssertTrue(privacy.contains("缓存"))
        XCTAssertFalse(privacy.contains("http://"))
        XCTAssertFalse(privacy.contains("https://"))

        let readme = try String(
            contentsOf: repoRoot.appendingPathComponent("README.md"),
            encoding: .utf8
        )
        XCTAssertFalse(readme.contains("## TODO"))
        XCTAssertTrue(readme.contains("源码入库"))
    }
}
