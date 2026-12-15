import XCTest
import UIKit

@MainActor
final class FinanceAgentEntryUITests: FinanceUITestCase {
    func testAgentCapsulesAreReachableOnRootTabsExceptSettings() {
        let app = launchPaperAgentJourney()

        assertRootAgentCapsuleOpensCodeInput(in: app, tab: "home", identifier: "header.action.agent.home")
        assertRootAgentCapsuleOpensCodeInput(in: app, tab: "watchlist", identifier: "header.action.agent.watchlist")
        assertRootAgentCapsuleOpensCodeInput(in: app, tab: "markets", identifier: "header.action.agent.markets")
        assertRootAgentCapsuleOpensCodeInput(in: app, tab: "paper", identifier: "header.action.agent.paper")

        app.buttons["tab.settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.settings"].waitForExistence(timeout: 5))
        for identifier in [
            "header.action.agent.home",
            "header.action.agent.watchlist",
            "header.action.agent.markets",
            "header.action.agent.paper",
            "header.action.agent.stock",
            "header.action.agent.settings",
        ] {
            XCTAssertFalse(
                app.descendants(matching: .any)[identifier].exists,
                "Settings must not expose Agent capsule \(identifier)"
            )
        }
    }

    func testStockDetailAgentEntrySkipsCodeInputAndReturnsToDetail() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000001"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["detail.refresh"].exists, "Detail refresh must remain next to the Agent capsule")
        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 5), "Stock detail header must expose the Agent capsule")
        assertMinimumTouchTarget(capsule)
        capsule.tap()

        XCTAssertFalse(
            app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 1),
            "Detail entry must skip the code-input page"
        )
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), "First detail analysis must show outbound confirmation")
        let accept = app.buttons["agent.confirm.accept"]
        XCTAssertTrue(waitForHittable(accept, timeout: 3))
        accept.tap()

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12),
            "Detail shortcut must reach the conversation conclusion"
        )

        app.buttons["navigation.back"].tap()
        let detailHeader = app.descendants(matching: .any)["header.detail.stock"]
        XCTAssertTrue(detailHeader.waitForExistence(timeout: 5), "Back from a detail-started session must return to detail")

        capsule.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        edgeSwipeBack(in: app, until: detailHeader)
        XCTAssertTrue(detailHeader.exists, "Edge swipe from a detail-started session must return to detail")
    }

    func testCodeInputAgentSessionReturnsToCodeInputOnBackAndEdgeSwipe() {
        let app = launchPaperAgentJourney()
        openPaperAgent(in: app)

        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["agent.confirm.page"].waitForExistence(timeout: 5))
        app.buttons["agent.confirm.accept"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))

        app.buttons["navigation.back"].tap()
        let codePage = app.descendants(matching: .any)["agent.code.page"]
        XCTAssertTrue(codePage.waitForExistence(timeout: 5), "Back from a code-started session must return to code input")

        app.buttons["agent.code.continue"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        edgeSwipeBack(in: app, until: codePage)
        XCTAssertTrue(codePage.exists, "Edge swipe from a code-started session must return to code input")
    }

    func testAgentSearchSelectsUSAndHKStocksAndEntersAnalysis() {
        let app = launchPaperAgentJourney()
        openPaperAgent(in: app)

        let searchEntry = app.buttons["agent.code.search"]
        XCTAssertTrue(searchEntry.waitForExistence(timeout: 4), "Code input must expose the HK/US search entry")
        assertMinimumTouchTarget(searchEntry)
        searchEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.search"].waitForExistence(timeout: 4))

        let field = app.textFields["market.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("Apple")

        let usResult = app.descendants(matching: .any)["search.result.us.AAPL"]
        XCTAssertTrue(usResult.waitForExistence(timeout: 5))
        usResult.tap()

        XCTAssertFalse(
            app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 1),
            "Picker-mode search must not open stock detail"
        )
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 6), "Selecting a US stock must enter analysis")
        app.buttons["agent.confirm.accept"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12),
            "US search selection must reach the conversation conclusion"
        )

        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 5))

        searchEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.search"].waitForExistence(timeout: 4))
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("00700")
        let hkResult = app.descendants(matching: .any)["search.result.hk.00700"]
        XCTAssertTrue(hkResult.waitForExistence(timeout: 5))
        hkResult.tap()

        XCTAssertFalse(
            app.descendants(matching: .any)["agent.confirm.page"].waitForExistence(timeout: 1.5),
            "Confirmation must stay dismissed after it has been persisted"
        )
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12),
            "HK search selection must reach the conversation conclusion"
        )
    }

    func testPaperAgentEntryAcceptsCodeAndShowsConfirmationThenConclusion() {
        let app = launchPaperAgentJourney()

        openPaperAgent(in: app)
        enterCode000001WithKeypad(in: app)

        let match = app.descendants(matching: .any)["agent.code.match"]
        XCTAssertTrue(match.waitForExistence(timeout: 5))
        XCTAssertTrue(
            match.label.localizedCaseInsensitiveContains("Ping An Bank")
                || String(describing: match.value ?? "").localizedCaseInsensitiveContains("Ping An Bank"),
            "Sixth digit must match the market fixture name: \(match.label)"
        )

        let continueButton = app.buttons["agent.code.continue"]
        XCTAssertTrue(waitForHittable(continueButton, timeout: 3))
        continueButton.tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), "First analysis must show outbound confirmation")
        XCTAssertTrue(app.descendants(matching: .any)["agent.confirm.sent"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["agent.confirm.not-sent"].exists)

        let accept = app.buttons["agent.confirm.accept"]
        XCTAssertTrue(waitForHittable(accept, timeout: 3))
        accept.tap()

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12),
            "Conversation must present a conclusion under the Agent fixture switch"
        )
    }

    func testPaperAgentConfirmationRevealsOutboundPayload() {
        let app = launchPaperAgentJourney()

        openPaperAgent(in: app)
        enterCode000001WithKeypad(in: app)

        let continueButton = app.buttons["agent.code.continue"]
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["agent.confirm.page"].waitForExistence(timeout: 5),
            "First analysis must show outbound confirmation"
        )
        let viewPayload = app.buttons["agent.confirm.view-payload"]
        XCTAssertTrue(waitForHittable(viewPayload, timeout: 3), "Payload disclosure entry must be hittable")
        viewPayload.tap()

        let payload = app.descendants(matching: .any)["agent.confirm.payload"]
        XCTAssertTrue(payload.waitForExistence(timeout: 12), "Tapping the disclosure must show agent.confirm.payload")
        let loaded = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", "[system]"),
            object: payload
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [loaded], timeout: 15),
            .completed,
            "Payload must become visible with the assembled stage-1 body, not a spinner"
        )
        let text = payload.label.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(text.isEmpty, "Outbound payload must be non-empty")
        XCTAssertTrue(
            payload.exists && (payload.isHittable || payload.frame.height > 0),
            "Outbound payload must be on screen"
        )
    }

    func testPaperAgentConfirmationAppearsOnlyOnce() {
        let app = launchPaperAgentJourney()

        openPaperAgent(in: app)
        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        app.buttons["agent.confirm.accept"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12))

        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 4))
        app.buttons["agent.code.continue"].tap()

        XCTAssertFalse(
            app.descendants(matching: .any)["agent.confirm.page"].waitForExistence(timeout: 1.5),
            "Confirmation must stay dismissed after it has been persisted"
        )
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12))
    }

    func testDetailEmptyBarsFailsWithoutDataQualityNoPlan() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000002"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8), "Detail header must expose the Agent capsule")
        capsule.tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        let blocked = app.descendants(matching: .any)["agent.conversation.blocked"]
        XCTAssertTrue(
            blocked.waitForExistence(timeout: 8),
            "Empty bars must surface a technical failure, not a diagnosis"
        )
        XCTAssertTrue(
            blocked.label.localizedCaseInsensitiveContains("No closed")
                || blocked.label.localizedCaseInsensitiveContains("No usable"),
            "English fixture must use the English failure resource: \(blocked.label)"
        )
        XCTAssertTrue(
            blocked.label.localizedCaseInsensitiveContains("Refresh market data")
                || blocked.label.localizedCaseInsensitiveContains("analyze again"),
            "Failure accessibility must include the localized next step: \(blocked.label)"
        )
        XCTAssertFalse(
            blocked.label.contains("没有可用"),
            "English fixture must not fall back to Chinese chrome: \(blocked.label)"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["agent.noplan.card"].waitForExistence(timeout: 1.5),
            "Empty data is no longer a data-quality No-Plan"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["agent.conversation.conclusion"].exists,
            "Empty-bar failure must not render a reference-plan conclusion"
        )
        let daily = app.descendants(matching: .any)["agent.pipeline.dailyKline"]
        XCTAssertTrue(daily.waitForExistence(timeout: 3))
        let dailySpoken = "\(daily.label) \(daily.value ?? "")"
        XCTAssertTrue(
            dailySpoken.localizedCaseInsensitiveContains("Failed")
                || dailySpoken.localizedCaseInsensitiveContains("No closed")
                || dailySpoken.localizedCaseInsensitiveContains("No usable")
                || dailySpoken.contains("失败")
                || dailySpoken.contains("没有可用"),
            "Daily K-line row must expose a failure label: \(dailySpoken)"
        )
    }

    func testAnalysisDestinationHidesCustomTabBarOnConfirmAndConversation() {
        let app = launchPaperAgentJourney()
        openPaperAgent(in: app)
        XCTAssertTrue(app.buttons["tab.paper"].waitForExistence(timeout: 3), "Code input must keep the custom tab bar")
        XCTAssertTrue(app.buttons["tab.home"].exists)

        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["agent.confirm.page"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.home"].exists, "Confirm must hide tab.home")
        XCTAssertFalse(app.buttons["tab.paper"].exists, "Confirm must hide tab.paper")

        app.buttons["agent.confirm.accept"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.home"].exists, "Conversation must hide tab.home")
        XCTAssertFalse(app.buttons["tab.paper"].exists, "Conversation must hide tab.paper")
        XCTAssertEqual(
            app.tabBars.count, 0,
            "Removing the custom bar must also hide the system bar it normally covers, "
                + "or its floating pill is left drawn alone"
        )
        let composer = app.descendants(matching: .any)["agent.followup.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 3))
        let window = app.windows.firstMatch
        XCTAssertEqual(
            composer.frame.maxY, window.frame.maxY, accuracy: 1,
            "The composer must own the bottom safe area with no leftover tab-bar band"
        )

        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab.paper"].waitForExistence(timeout: 3), "Returning to code input must restore the tab bar")
        XCTAssertTrue(app.buttons["tab.home"].exists)
    }

    func testStockDetailAgentJourneyHidesTabBarAndReturnsFromFullShell() {
        let app = launchPaperAgentJourney()
        app.buttons["tab.watchlist"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.watchlist"].waitForExistence(timeout: 8))
        let row = app.descendants(matching: .any)["watchlist.row.sh.000001"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Full-shell detail entry needs the default watchlist row")
        row.tap()

        let detailHeader = app.descendants(matching: .any)["header.detail.stock"]
        XCTAssertTrue(detailHeader.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 3), "Stock detail must keep the custom tab bar")

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 5))
        capsule.tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.home"].exists)
        XCTAssertFalse(app.buttons["tab.paper"].exists)
        app.buttons["agent.confirm.accept"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.home"].exists)
        XCTAssertFalse(app.buttons["tab.paper"].exists)

        app.buttons["navigation.back"].tap()
        XCTAssertTrue(detailHeader.waitForExistence(timeout: 5), "Back from a detail-started session must return to detail")
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 3), "Detail must restore the custom tab bar")

        capsule.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        edgeSwipeBack(in: app, until: detailHeader)
        XCTAssertTrue(detailHeader.exists, "Edge swipe from a detail-started session must return to detail")
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 3))
    }
}
