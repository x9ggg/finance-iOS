import XCTest
import UIKit

@MainActor
final class FinanceLaunchUITests: FinanceUITestCase {
    func testApplicationLaunchesToCustomFiveTabShell() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 8))
        for identifier in ["tab.home", "tab.watchlist", "tab.markets", "tab.paper", "tab.settings"] {
            let tab = app.buttons[identifier]
            XCTAssertTrue(tab.waitForExistence(timeout: 8), "Missing custom tab \(identifier)")
            XCTAssertTrue(tab.isHittable, "Custom tab must accept input: \(identifier)")
        }
        XCTAssertFalse(app.buttons["tab.news"].exists, "News must no longer consume a primary tab")

        app.buttons["tab.paper"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["paper.account.summary"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["paper.total-assets"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["paper.broker-boundary"].exists)
        XCTAssertFalse(app.staticTexts["Coming Soon"].exists)
    }

    func testRootHeaderReachesNewsWithCustomDetailHeaderAndBackControl() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["header.root.home"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["header.session.home"].exists)
        let search = app.buttons["header.search.home"]
        XCTAssertTrue(search.exists)
        assertMinimumTouchTarget(search)

        let newsEntry = app.buttons["home.news.more"]
        XCTAssertTrue(
            revealForCoordinateTap(newsEntry, bySwiping: app, direction: .up),
            "News must remain reachable from Home"
        )
        newsEntry.tap()

        XCTAssertTrue(app.descendants(matching: .any)["header.detail.news"].waitForExistence(timeout: 3))
        let back = app.buttons["navigation.back"]
        XCTAssertTrue(back.exists)
        XCTAssertEqual(back.label, "Back")
        assertMinimumTouchTarget(back)
        back.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.home"].waitForExistence(timeout: 3))
    }

    func testEverySectionSearchPageSupportsSystemEdgeSwipeBack() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        for section in ["home", "watchlist", "markets", "paper", "settings"] {
            let tab = app.buttons["tab.\(section)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 8))
            tab.tap()

            let search = app.buttons["header.search.\(section)"]
            XCTAssertTrue(search.waitForExistence(timeout: 3))
            search.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["header.detail.search"].waitForExistence(timeout: 3),
                "Search must use custom secondary chrome in \(section)"
            )
            XCTAssertTrue(
                waitForHittable(app.textFields["market.search"], timeout: 3),
                "Search content must be settled before exercising the system gesture"
            )

            let rootHeader = app.descendants(matching: .any)["header.root.\(section)"]
            edgeSwipeBack(in: app, until: rootHeader)
            XCTAssertTrue(
                rootHeader.waitForExistence(timeout: 3),
                "System edge swipe must pop the \(section) navigation stack"
            )
        }
    }

    func testEveryHomeLauncherSecondaryPageSupportsSystemEdgeSwipeBack() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["header.root.home"].waitForExistence(timeout: 8))
        scrollToStart(app)
        let launcherStrip = app.scrollViews["home.launcher.scroll"]
        XCTAssertTrue(launcherStrip.waitForExistence(timeout: 5))
        let routes = [
            (launcher: "打板雷达", label: "Limit-up Radar", header: "limit-up"),
            (launcher: "龙虎榜", label: "Dragon-Tiger List", header: "dragon-tiger"),
            (launcher: "资金流", label: "Capital Flow", header: "fund-flow"),
            (launcher: "涨跌统计", label: "Market Breadth", header: "market-stats"),
            (launcher: "板块排行", label: "Sector Rankings", header: "boards"),
            (launcher: "新股日历", label: "IPO Calendar", header: "ipo"),
            (launcher: "可转债", label: "Convertible Bonds", header: "convertible-bonds"),
        ]

        for route in routes {
            let launcher = app.buttons["home.launcher.\(route.launcher)"]
            XCTAssertTrue(
                revealForCoordinateTap(launcher, bySwiping: launcherStrip, direction: .left),
                "Home launcher must remain reachable: \(route.launcher)"
            )
            launcher.tap()

            let detailHeader = app.descendants(matching: .any)["header.detail.\(route.header)"]
            XCTAssertTrue(
                detailHeader.waitForExistence(timeout: 4),
                "Launcher \(route.launcher) must use custom secondary chrome"
            )
            let rootHeader = app.descendants(matching: .any)["header.root.home"]
            edgeSwipeBack(in: app, until: rootHeader)
            XCTAssertTrue(
                rootHeader.waitForExistence(timeout: 3),
                "System edge swipe must pop launcher \(route.launcher)"
            )
            XCTAssertFalse(detailHeader.exists)
        }
    }

    func testSettingsSecondaryPagesSupportSystemEdgeSwipeBack() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        let settings = app.buttons["tab.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.settings"].waitForExistence(timeout: 3))
        let settingsList = app.scrollViews["settings.list"]
        XCTAssertTrue(settingsList.waitForExistence(timeout: 3))
        scrollToStart(settingsList)

        let routes = [
            (row: "data-source", header: "data-source"),
            (row: "unsupported", header: "unsupported-catalog"),
            (row: "limitations", header: "data-limitations"),
        ]
        for route in routes {
            let link = app.buttons["settings.row.\(route.row)"]
            XCTAssertTrue(
                revealForCoordinateTap(link, bySwiping: settingsList, direction: .up),
                "Settings route must remain reachable: \(route.row)"
            )
            link.tap()

            let detailHeader = app.descendants(matching: .any)["header.detail.\(route.header)"]
            XCTAssertTrue(detailHeader.waitForExistence(timeout: 4))
            let rootHeader = app.descendants(matching: .any)["header.root.settings"]
            edgeSwipeBack(in: app, until: rootHeader)
            XCTAssertTrue(rootHeader.waitForExistence(timeout: 3))
            XCTAssertFalse(detailHeader.exists)
        }

        let limitations = app.buttons["settings.row.limitations"]
        XCTAssertTrue(revealForCoordinateTap(limitations, bySwiping: settingsList, direction: .up))
        limitations.tap()
        let privacy = app.buttons["settings.row.privacy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 3))
        privacy.tap()
        let privacyHeader = app.descendants(matching: .any)["header.detail.privacy"]
        XCTAssertTrue(privacyHeader.waitForExistence(timeout: 3))
        let limitationsHeader = app.descendants(matching: .any)["header.detail.data-limitations"]
        edgeSwipeBack(in: app, until: limitationsHeader)
        XCTAssertTrue(limitationsHeader.waitForExistence(timeout: 3))
        XCTAssertFalse(privacyHeader.exists)
    }

    func testNestedStockBoardAndUnsupportedPagesSupportSystemEdgeSwipeBack() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        app.buttons["tab.watchlist"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.watchlist"].waitForExistence(timeout: 8))
        let stock = app.descendants(matching: .any)["watchlist.row.sh.000001"]
        XCTAssertTrue(stock.waitForExistence(timeout: 5))
        stock.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 4))
        assertMinimumTouchTarget(app.buttons["navigation.back"])
        assertMinimumTouchTarget(app.descendants(matching: .any)["detail.refresh"])
        assertMinimumTouchTarget(app.descendants(matching: .any)["detail.watchlist.toggle"])
        let watchlistRootHeader = app.descendants(matching: .any)["header.root.watchlist"]
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).press(
            forDuration: 0.05,
            thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5))
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 1),
            "A short system edge swipe must cancel without popping the stock detail"
        )
        edgeSwipeBack(in: app, until: watchlistRootHeader)
        XCTAssertTrue(watchlistRootHeader.waitForExistence(timeout: 3))

        app.buttons["tab.home"].tap()
        scrollToStart(app)
        let launcherStrip = app.scrollViews["home.launcher.scroll"]
        XCTAssertTrue(launcherStrip.waitForExistence(timeout: 4))
        let boards = app.buttons["home.launcher.板块排行"]
        XCTAssertTrue(revealForCoordinateTap(boards, bySwiping: launcherStrip, direction: .left))
        boards.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.boards"].waitForExistence(timeout: 4))
        let board = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Fixture Industry")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 4))
        board.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.board-detail"].waitForExistence(timeout: 4))
        let boardsHeader = app.descendants(matching: .any)["header.detail.boards"]
        edgeSwipeBack(in: app, until: boardsHeader)
        XCTAssertTrue(boardsHeader.waitForExistence(timeout: 3))
        let homeRootHeader = app.descendants(matching: .any)["header.root.home"]
        edgeSwipeBack(in: app, until: homeRootHeader)
        XCTAssertTrue(homeRootHeader.waitForExistence(timeout: 3))

        app.buttons["tab.settings"].tap()
        let settingsList = app.scrollViews["settings.list"]
        XCTAssertTrue(settingsList.waitForExistence(timeout: 3))
        scrollToStart(settingsList)
        let unsupported = app.buttons["settings.row.unsupported"]
        XCTAssertTrue(revealForCoordinateTap(unsupported, bySwiping: settingsList, direction: .up))
        unsupported.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.unsupported-catalog"].waitForExistence(timeout: 4))
        let firstCapability = app.buttons["unsupported.row.level2-ten-thousand-queue"]
        XCTAssertTrue(firstCapability.waitForExistence(timeout: 4))
        firstCapability.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.unsupported-detail"].waitForExistence(timeout: 4))
        let unsupportedCatalogHeader = app.descendants(matching: .any)["header.detail.unsupported-catalog"]
        edgeSwipeBack(in: app, until: unsupportedCatalogHeader)
        XCTAssertTrue(unsupportedCatalogHeader.waitForExistence(timeout: 3))
        let settingsRootHeader = app.descendants(matching: .any)["header.root.settings"]
        edgeSwipeBack(in: app, until: settingsRootHeader)
        XCTAssertTrue(settingsRootHeader.waitForExistence(timeout: 3))
    }

    func testColdLaunchReportsInteractiveShellWithinOneSecond() throws {
#if DEBUG
        throw XCTSkip("Cold-launch budget is measured on an optimized Release build")
#else
        let app = XCUIApplication()
        app.launchArguments += ["-UITEST_LAUNCH_METRICS", "YES"]
        app.launch()

        let shell = app.descendants(matching: .any)["app.shell"]
        XCTAssertTrue(shell.waitForExistence(timeout: 8))
        let metric = try XCTUnwrap(shell.value as? String)
        XCTAssertTrue(metric.hasPrefix("kernel:"), "Launch metric must use the kernel process-start clock")
        let measured = try XCTUnwrap(Double(metric.dropFirst("kernel:".count)))
        XCTAssertLessThan(measured, 1, "process-start-to-interactive-shell must stay below one second")
        let firstTab = app.buttons["tab.home"]
        XCTAssertTrue(firstTab.exists)
        XCTAssertTrue(firstTab.isHittable, "The measured shell must already accept navigation input")
#endif
    }

    func testEnglishLocalizesTheFiveSectionShell() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        for (identifier, title) in [
            ("tab.home", "Home"),
            ("tab.watchlist", "Watchlist"),
            ("tab.markets", "Markets"),
            ("tab.paper", "Paper"),
            ("tab.settings", "Settings"),
        ] {
            let tab = app.buttons[identifier]
            XCTAssertTrue(tab.waitForExistence(timeout: 8), "Missing localized tab: \(title)")
            XCTAssertEqual(tab.label, title)
        }
        let localizedHomeElements = [
            (app.buttons["home.hero.sh.000001"], "Shanghai Composite"),
            (app.descendants(matching: .any)["home.breadth.title"], "Market Overview"),
            (app.descendants(matching: .any)["home.launcher.title"], "Tools"),
            (app.descendants(matching: .any)["home.news"], "Headlines"),
        ]
        for (element, title) in localizedHomeElements {
            XCTAssertTrue(
                revealForCoordinateTap(element, bySwiping: app, direction: .up),
                "Missing localized home shell text: \(title)"
            )
            XCTAssertTrue(
                element.label.localizedCaseInsensitiveContains(title),
                "Unexpected localized label: \(element.label)"
            )
        }
    }

    func testIPadUsesCenteredLimitedSingleColumnInLandscape() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad-only shell acceptance")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let column = app.descendants(matching: .any)["app.column"]
        XCTAssertTrue(column.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["app.sidebar"].exists)
        XCTAssertLessThanOrEqual(column.frame.width, 722, "The content column must stay capped at 720 points")
        XCTAssertEqual(column.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 2)

        for section in ["home", "watchlist", "markets", "paper", "settings"] {
            let tab = app.buttons["tab.\(section)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 3))
            tab.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["header.root.\(section)"].waitForExistence(timeout: 3),
                "The centered shell must keep \(section) operable"
            )
        }
    }

    func testIPhoneLandscapeKeepsAllPrimarySectionsOperable() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("iPhone-only shell acceptance")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        for section in ["home", "watchlist", "markets", "paper", "settings"] {
            let tab = app.buttons["tab.\(section)"]
            XCTAssertTrue(tab.waitForExistence(timeout: 8))
            tab.tap()
            XCTAssertTrue(app.descendants(matching: .any)["header.root.\(section)"].waitForExistence(timeout: 3))
        }
    }

    func testDarkModeAccessibilityTextAndVoiceOverLabelsRemainOperable() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-AppleInterfaceStyle", "Dark",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
        ]
        app.launch()

        for (identifier, title) in [
            ("tab.home", "Home"),
            ("tab.watchlist", "Watchlist"),
            ("tab.markets", "Markets"),
            ("tab.paper", "Paper"),
            ("tab.settings", "Settings"),
        ] {
            let accessibleControl = app.buttons[identifier]
            XCTAssertTrue(accessibleControl.waitForExistence(timeout: 8))
            XCTAssertTrue(accessibleControl.exists, "Missing VoiceOver-labelled control: \(title)")
            XCTAssertTrue(accessibleControl.isHittable, "Large text made the control inoperable: \(title)")
            XCTAssertEqual(accessibleControl.label, title)
        }

        XCTAssertEqual(app.buttons["header.search.home"].label, "Search")
        let session = app.descendants(matching: .any)["header.session.home"]
        XCTAssertTrue(session.exists)
        XCTAssertFalse((session.value as? String ?? "").isEmpty, "Market status must expose an accessibility value")
    }

    func testTabRoundTripsPreserveScrollAndPushedNavigationState() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        app.buttons["tab.settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.settings"].waitForExistence(timeout: 8))
        let settingsList = app.scrollViews["settings.list"]
        let about = app.descendants(matching: .any)["settings.group.about"]
        for _ in 0..<5 where !about.isHittable { settingsList.swipeUp() }
        XCTAssertTrue(waitForHittable(about, timeout: 3), "Settings must scroll to the bottom section")
        let beforeRoundTripY = about.frame.midY

        app.buttons["tab.markets"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.markets"].waitForExistence(timeout: 3))
        app.buttons["tab.settings"].tap()
        XCTAssertTrue(waitForHittable(about, timeout: 3), "Returning to Settings must preserve its scroll position")
        XCTAssertEqual(about.frame.midY, beforeRoundTripY, accuracy: 24)

        app.buttons["tab.home"].tap()
        let newsEntry = app.buttons["home.news.more"]
        XCTAssertTrue(revealForCoordinateTap(newsEntry, bySwiping: app, direction: .up))
        newsEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.news"].waitForExistence(timeout: 3))

        app.buttons["tab.markets"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.markets"].waitForExistence(timeout: 3))
        app.buttons["tab.home"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["header.detail.news"].waitForExistence(timeout: 3),
            "Returning to Home must preserve the pushed News route"
        )
    }
}
