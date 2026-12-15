import XCTest
import UIKit

final class FinanceLaunchUITests: XCTestCase {
    func testStockDetailShowsSourcedQuoteMetricsPeriodsAndPersistentActions() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000001"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["detail.quote.price"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["load.state.fresh"].exists)

        for field in ["open", "high", "low", "previous-close", "volume", "amount"] {
            XCTAssertTrue(
                app.descendants(matching: .any)["detail.metric.\(field)"].exists,
                "The fixture-backed field must be visible: \(field)"
            )
        }
        for unavailableField in ["turnover-rate", "amplitude", "volume-ratio", "pe", "pb", "market-cap"] {
            XCTAssertFalse(
                app.descendants(matching: .any)["detail.metric.\(unavailableField)"].exists,
                "An unsourced metric cell must be omitted: \(unavailableField)"
            )
        }

        for period in ["minute", "five-day", "day", "week", "month", "intraday"] {
            XCTAssertTrue(app.buttons["detail.period.\(period)"].exists, "Missing period control: \(period)")
        }
        let minuteChart = app.descendants(matching: .any)["detail.chart.minute"]
        XCTAssertTrue(minuteChart.waitForExistence(timeout: 5))
        minuteChart.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).press(
            forDuration: 0.35,
            thenDragTo: minuteChart.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
        )
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].exists)

        app.buttons["detail.period.day"].tap()
        let klineChart = app.descendants(matching: .any)["detail.chart.kline"]
        XCTAssertTrue(klineChart.waitForExistence(timeout: 5))
        klineChart.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).press(
            forDuration: 0.35,
            thenDragTo: klineChart.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
        )
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].exists)

        let watchlist = app.buttons["detail.watchlist.toggle"]
        let paperBuy = app.buttons["detail.action.paper-buy"]
        XCTAssertTrue(watchlist.exists)
        XCTAssertTrue(paperBuy.exists)
        XCTAssertTrue(watchlist.isHittable)
        XCTAssertTrue(paperBuy.isHittable)

        paperBuy.tap()
        XCTAssertTrue(app.descendants(matching: .any)["paper.order.ticket"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Ping An Bank"].exists)
        XCTAssertTrue(app.buttons["paper.order.last-price"].waitForExistence(timeout: 4))
    }

    func testStockDetailLoadsDepthProfileAndNewsOnlyAsTheyBecomeVisible() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000001"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["detail.quote.price"].waitForExistence(timeout: 8))
        let scroll = app.scrollViews["detail.scroll"]
        XCTAssertTrue(scroll.exists)
        let paperBuy = app.buttons["detail.action.paper-buy"]
        XCTAssertTrue(paperBuy.exists)

        let book = app.buttons["detail.depth.book"]
        XCTAssertTrue(revealForCoordinateTap(book, bySwiping: scroll, direction: .up))
        XCTAssertTrue(book.isSelected)
        let trades = app.buttons["detail.depth.trades"]
        XCTAssertTrue(trades.exists)
        trades.tap()
        XCTAssertTrue(app.staticTexts["No trade details"].waitForExistence(timeout: 4))

        let profile = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "F10 Profile")).firstMatch
        XCTAssertTrue(revealByTrailingEdgeSwipes(profile, in: scroll))
        XCTAssertTrue(app.staticTexts["No profile data"].waitForExistence(timeout: 4))

        let news = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Stock News")).firstMatch
        XCTAssertTrue(revealByTrailingEdgeSwipes(news, in: scroll))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Fixture stock 000001")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(paperBuy.exists, "The action bar must remain present after scrolling through deferred sections")
    }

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

    func testPaperOrderTicketAdjustsPriceAndQuantityAndCreatesPendingOrder() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        let paperTab = app.buttons["tab.paper"]
        XCTAssertTrue(paperTab.waitForExistence(timeout: 8))
        paperTab.tap()

        let buy = app.buttons["paper.order.open.buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 3))
        buy.tap()
        XCTAssertTrue(app.descendants(matching: .any)["paper.order.ticket"].waitForExistence(timeout: 3))

        let search = app.textFields["paper.order.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("000001")

        let result = app.buttons["paper.order.search.result.sz.000001"]
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        result.tap()

        let priceDown = app.buttons["paper.order.price.decrement"]
        let quantityUp = app.buttons["paper.order.quantity.increment"]
        XCTAssertTrue(priceDown.waitForExistence(timeout: 4))
        XCTAssertTrue(quantityUp.exists)
        XCTAssertTrue(app.descendants(matching: .any)["paper.order.fee-basis"].exists)
        priceDown.tap()
        quantityUp.tap()

        let submit = app.buttons["paper.order.submit"]
        XCTAssertTrue(submit.isHittable)
        submit.tap()

        XCTAssertTrue(app.buttons["paper.section.orders"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Pending"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Ping An Bank"].exists)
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

    func testAShareToolkitPagesExposeChipsEmptyReasonsAndStableIdentifiers() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"

        app.launchEnvironment["UITEST_PAGE"] = "pool"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["header.detail.limit-up"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["pool.kind"].exists)
        for pool in ["limitUp", "broken", "limitDown", "strong"] {
            XCTAssertTrue(app.buttons["pool.kind.\(pool)"].exists, "Missing pool chip: \(pool)")
        }
        XCTAssertTrue(app.descendants(matching: .any)["pool.empty"].waitForExistence(timeout: 5))

        app.buttons["pool.kind.broken"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pool.empty"].waitForExistence(timeout: 5))
        app.buttons["pool.kind.limitDown"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pool.empty"].waitForExistence(timeout: 5))
        app.buttons["pool.kind.strong"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pool.empty"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchEnvironment["UITEST_PAGE"] = "lhb"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.dragon-tiger"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["load.state.unsupported"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["dragon-tiger.provenance"].exists)

        app.terminate()
        app.launchEnvironment["UITEST_PAGE"] = "ipo"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.ipo"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["ipo.empty"].waitForExistence(timeout: 5))
    }

    func testRemainingMarketToolPagesExposeRedesignedStatesAndControls() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"

        app.launchEnvironment["UITEST_PAGE"] = "stats"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.market-stats"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["load.state.unsupported"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchEnvironment["UITEST_PAGE"] = "fflow"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.fund-flow"].waitForExistence(timeout: 8))
        for sort in ["mainNetDesc", "mainRatioDesc", "changePercentDesc"] {
            XCTAssertTrue(app.buttons["fund-flow.sort.\(sort)"].exists, "Missing fund-flow sort chip: \(sort)")
        }
        XCTAssertTrue(app.descendants(matching: .any)["load.state.unsupported"].waitForExistence(timeout: 5))
        let ratioSort = app.buttons["fund-flow.sort.mainRatioDesc"]
        ratioSort.tap()
        XCTAssertTrue(ratioSort.isSelected)
        let changeSort = app.buttons["fund-flow.sort.changePercentDesc"]
        changeSort.tap()
        XCTAssertTrue(changeSort.isSelected)

        app.terminate()
        app.launchEnvironment["UITEST_PAGE"] = "cb"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.convertible-bonds"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["load.state.unsupported"].waitForExistence(timeout: 5))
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

    func testEnglishInAppOverrideLocalizesTheSettingsShell() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-appLanguage", "english",
        ]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        let settings = app.buttons["tab.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let scroll = app.scrollViews["settings.list"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))

        for group in ["display", "data-source", "privacy-diagnostics", "about"] {
            let section = app.descendants(matching: .any)["settings.group.\(group)"]
            XCTAssertTrue(
                revealForCoordinateTap(section, bySwiping: scroll, direction: .up),
                "Missing settings group: \(group)"
            )
        }
        scrollToStart(scroll)

        let expectedRows = [
            ("appearance", "Appearance"),
            ("language", "Language"),
            ("gain-loss-colors", "Gain/Loss Colors"),
            ("data-source", "Data Source"),
            ("refresh", "Auto Refresh"),
            ("unsupported", "Unsupported Catalog"),
            ("limitations", "Data Limitations"),
            ("cache", "Clear Cache"),
            ("version", "Version"),
        ]
        for (identifier, title) in expectedRows {
            let row = app.buttons["settings.row.\(identifier)"]
            XCTAssertTrue(
                revealForCoordinateTap(row, bySwiping: scroll, direction: .up),
                "Missing localized settings row: \(title)"
            )
            XCTAssertTrue(row.label.localizedCaseInsensitiveContains(title))
            let currentValue = String(describing: row.value ?? "")
            XCTAssertFalse(currentValue.isEmpty, "Every settings row must expose its current value")
        }

        XCTAssertFalse(app.buttons["settings.row.diagnostics-export"].exists)
        XCTAssertFalse(app.buttons["settings.row.diagnostics-share"].exists)
        XCTAssertFalse(app.buttons["settings.row.privacy"].exists)
        XCTAssertFalse(app.buttons["settings.paper.reset"].exists)

        scrollToStart(scroll)
        let appearance = app.buttons["settings.row.appearance"]
        XCTAssertTrue(revealForCoordinateTap(appearance, bySwiping: scroll, direction: .down))
        appearance.tap()
        let light = app.buttons["settings.choice.appearance.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 3))
        light.tap()
        app.buttons["navigation.back"].tap()
        XCTAssertTrue(waitForValue(appearance, containing: "Light", timeout: 3))
    }

    func testSettingsKeepsDiagnosticsReachableAndClearsVisibleCacheOccupancy() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["home.hero.sh.000001"].waitForExistence(timeout: 8))
        app.buttons["tab.settings"].tap()
        let scroll = app.scrollViews["settings.list"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))

        let cache = app.buttons["settings.row.cache"]
        XCTAssertTrue(revealForCoordinateTap(cache, bySwiping: scroll, direction: .up))
        XCTAssertTrue(String(describing: cache.value ?? "").localizedCaseInsensitiveContains("cached"))
        cache.tap()
        XCTAssertTrue(app.alerts["Response Cache"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.alerts["Response Cache"].staticTexts["Cache cleared"].exists)
        app.alerts["Response Cache"].buttons["OK"].tap()
        XCTAssertTrue(waitForValue(cache, containing: "0 cached", timeout: 3))

        let limitations = app.buttons["settings.row.limitations"]
        XCTAssertTrue(revealForCoordinateTap(limitations, bySwiping: scroll, direction: .up))
        limitations.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.data-limitations"].waitForExistence(timeout: 3))

        XCTAssertTrue(app.buttons["settings.row.diagnostics-export"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["settings.row.privacy"].exists)
        XCTAssertTrue(app.buttons["settings.paper.reset"].exists)
        app.buttons["settings.row.diagnostics-export"].tap()
        XCTAssertTrue(app.buttons["settings.row.diagnostics-share"].waitForExistence(timeout: 3))

        app.buttons["settings.row.privacy"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.privacy"].waitForExistence(timeout: 3))
        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.buttons["settings.paper.reset"].waitForExistence(timeout: 3))
        app.buttons["settings.paper.reset"].tap()
        XCTAssertTrue(app.alerts["Reset Paper Account?"].waitForExistence(timeout: 3))
        app.alerts["Reset Paper Account?"].buttons["Cancel"].tap()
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

    func testLiveAshareTracerReachesNormalizedTencentSnapshot() throws {
        guard ProcessInfo.processInfo.environment["RUN_LIVE_PROVIDER_TESTS"] == "1" else {
            throw XCTSkip("Opt-in public-provider integration test")
        }

        let app = XCUIApplication()
        app.launchArguments += ["-dataSource", "automatic"]
        app.launchEnvironment["UITEST_DETAIL"] = "sh.600000"
        app.launch()

        XCTAssertTrue(
            app.staticTexts["腾讯财经"].waitForExistence(timeout: 12),
            "The live A-share detail must show the actual routed source"
        )
        XCTAssertTrue(app.staticTexts["今开"].exists)
    }

    func testThreeMarketSearchAddRefreshDetailAndDeleteJourney() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_EMPTY_WATCHLIST"] = "1"
        app.launch()

        app.buttons["tab.watchlist"].tap()
        XCTAssertTrue(app.buttons["Search to Add"].waitForExistence(timeout: 3))
        app.buttons["Search to Add"].tap()

        let search = app.textFields["market.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        for (index, item) in [
            ("Tencent", "hk.00700"),
            ("Apple", "us.AAPL"),
            ("000001", "sz.000001"),
        ].enumerated() {
            let (term, id) = item
            search.tap()
            if index > 0 {
                search.typeKey("a", modifierFlags: .command)
                search.typeKey(.delete, modifierFlags: [])
            }
            search.typeText(term)
            // iOS 26 may surface software-keyboard keys as legacy buttons while
            // text input is active. Query the stable accessibility identifier
            // across the full accessibility tree so the result control remains
            // the object under test.
            let toggle = app.descendants(matching: .any)["watchlist.toggle.\(id)"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 3), "Missing search result for \(id)")
            toggle.tap()
        }

        let searchBack = app.buttons["navigation.back"]
        XCTAssertTrue(searchBack.waitForExistence(timeout: 2))
        searchBack.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.watchlist"].waitForExistence(timeout: 3))

        let hongKongFilter = app.buttons["watchlist.filter.hk"]
        XCTAssertTrue(hongKongFilter.waitForExistence(timeout: 3))
        hongKongFilter.tap()
        XCTAssertTrue(app.descendants(matching: .any)["watchlist.row.hk.00700"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["watchlist.row.us.AAPL"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["watchlist.row.sz.000001"].exists)
        app.buttons["watchlist.filter.all"].tap()

        for (id, currency) in [
            ("hk.00700", "HKD"),
            ("us.AAPL", "USD"),
            ("sz.000001", "CNY"),
        ] {
            let row = app.descendants(matching: .any)["watchlist.row.\(id)"]
            XCTAssertTrue(row.waitForExistence(timeout: 3), "Missing watchlist row \(id)")
            row.tap()
            XCTAssertTrue(app.staticTexts[currency].waitForExistence(timeout: 3))
            let back = app.buttons["navigation.back"]
            XCTAssertTrue(back.waitForExistence(timeout: 3))
            back.tap()
        }

        let firstRow = app.descendants(matching: .any)["watchlist.row.hk.00700"]
        firstRow.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 2))
        app.buttons["Delete"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["watchlist.row.hk.00700"].exists)
    }

    func testSearchRedesignSupportsDirectWatchlistActionsRecentViewsAndHistoryChips() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_EMPTY_WATCHLIST"] = "1"
        app.launch()

        app.buttons["header.search.home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.search"].waitForExistence(timeout: 3))

        let search = app.textFields["market.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        XCTAssertEqual(search.placeholderValue, "Code / Name / Pinyin")
        search.tap()
        search.typeText("Apple")

        let result = app.descendants(matching: .any)["search.result.us.AAPL"]
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        XCTAssertTrue(result.label.contains("Apple"))
        XCTAssertTrue(result.label.contains("AAPL"))
        XCTAssertTrue(result.label.contains("U.S."))

        let toggle = app.buttons["watchlist.toggle.us.AAPL"]
        XCTAssertTrue(toggle.exists)
        toggle.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.search"].exists, "The row action must not open detail")

        result.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 4))
        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.search"].waitForExistence(timeout: 3))

        app.buttons["market.search.clear"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["search.recent.us.AAPL"].waitForExistence(timeout: 3))
        let historyChip = app.buttons["search.history.0"]
        XCTAssertTrue(historyChip.exists)
        historyChip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["search.result.us.AAPL"].waitForExistence(timeout: 3))
    }

    func testWatchlistRedesignFiltersCyclesFieldsAndPersistsDragReorderingWithoutEditControls() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        app.buttons["tab.watchlist"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.watchlist"].waitForExistence(timeout: 8))

        let allFilter = app.buttons["watchlist.filter.all"]
        let aShareFilter = app.buttons["watchlist.filter.aShare"]
        XCTAssertTrue(allFilter.waitForExistence(timeout: 3))
        XCTAssertTrue(aShareFilter.exists)
        XCTAssertTrue(app.descendants(matching: .any)["watchlist.summary"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["watchlist.table.header"].exists)

        aShareFilter.tap()
        XCTAssertTrue(aShareFilter.isSelected)
        allFilter.tap()

        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.exists)
        for _ in 0..<3 {
            list.swipeUp()
            list.swipeDown()
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["watchlist.table.header"].exists,
            "Repeated scrolling must preserve the reused watchlist table"
        )

        let fieldCycle = app.buttons["watchlist.field.cycle"]
        XCTAssertTrue(fieldCycle.exists)
        let initialField = fieldCycle.value as? String
        var observedFields = Set<String>()
        for _ in 0..<5 {
            if let value = fieldCycle.value as? String { observedFields.insert(value) }
            fieldCycle.tap()
        }
        XCTAssertEqual(observedFields.count, 5, "The column header must cycle through all five fields")
        XCTAssertEqual(fieldCycle.value as? String, initialField)
        fieldCycle.tap()
        XCTAssertNotEqual(fieldCycle.value as? String, initialField)

        let rows = [
            ("sh.000001", app.descendants(matching: .any)["watchlist.row.sh.000001"]),
            ("sz.399001", app.descendants(matching: .any)["watchlist.row.sz.399001"]),
            ("sh.600000", app.descendants(matching: .any)["watchlist.row.sh.600000"]),
        ]
        for (_, row) in rows {
            XCTAssertTrue(row.waitForExistence(timeout: 3))
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["watchlist.sparkline.sh.000001"].waitForExistence(timeout: 5),
            "A visible watchlist row must load its shared intraday sparkline"
        )
        XCTAssertTrue(
            ((rows[2].1.value as? String) ?? "").isEmpty,
            "A row without a quote must leave sourced numeric cells blank"
        )

        let reorderControls = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH[c] %@", "Reorder")
        )
        XCTAssertEqual(reorderControls.count, 0, "Custom drag sorting must not expose system reorder handles")
        XCTAssertFalse(app.buttons["watchlist.edit"].exists, "The redesigned header must not expose Edit mode")
        XCTAssertEqual(
            app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Delete")).count,
            0,
            "Delete circles must stay hidden until the user swipes a row"
        )

        let orderedRows = rows.sorted { $0.1.frame.midY < $1.1.frame.midY }
        let movingRow = orderedRows[0]
        let anchorRow = orderedRows[1]
        let destinationRow = try XCTUnwrap(orderedRows.last)
        let start = movingRow.1.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = destinationRow.1.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        start.press(forDuration: 1, thenDragTo: end)
        XCTAssertGreaterThan(
            movingRow.1.frame.midY,
            anchorRow.1.frame.midY,
            "Long-pressing and dragging the row must move it without Edit mode"
        )

        let cycledField = fieldCycle.value as? String
        app.terminate()
        app.launch()
        app.buttons["tab.watchlist"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.watchlist"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["watchlist.field.cycle"].value as? String, cycledField)
        XCTAssertGreaterThan(
            app.descendants(matching: .any)["watchlist.row.\(movingRow.0)"].frame.midY,
            app.descendants(matching: .any)["watchlist.row.\(anchorRow.0)"].frame.midY,
            "The reordered watchlist must survive relaunch"
        )
    }

    func testHomeMarketsNewsAndStockNewsDiscoveryJourney() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["home.launcher"].waitForExistence(timeout: 5))
        app.buttons["tab.markets"].tap()
        if app.buttons["Gainers"].waitForExistence(timeout: 3) { app.buttons["Gainers"].tap() }
        if app.buttons["Volume"].exists { app.buttons["Volume"].tap() }
        app.buttons["tab.home"].tap()
        let newsEntry = app.buttons["home.news.more"]
        XCTAssertTrue(revealForCoordinateTap(newsEntry, bySwiping: app, direction: .up))
        newsEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.news"].waitForExistence(timeout: 3))
        if app.buttons["Live"].waitForExistence(timeout: 2) { app.buttons["Live"].tap() }
        let loadMore = app.descendants(matching: .any)["news.loadMore"]
        if loadMore.waitForExistence(timeout: 3) { loadMore.tap() }
    }

    func testNewsRedesignSwitchesChannelsClearsOldRowsAndLoadsMore() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        let newsEntry = app.buttons["home.news.more"]
        XCTAssertTrue(revealForCoordinateTap(newsEntry, bySwiping: app, direction: .up))
        newsEntry.tap()

        let header = app.descendants(matching: .any)["header.detail.news"]
        XCTAssertTrue(header.waitForExistence(timeout: 3))
        let subtitle = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "5 channels")
        ).firstMatch
        XCTAssertTrue(subtitle.exists)
        XCTAssertTrue(subtitle.label.contains("Automatic"))

        for channel in ["flash", "headline", "company", "global", "strategy"] {
            XCTAssertTrue(app.buttons["news.channel.\(channel)"].exists, "Missing channel chip: \(channel)")
        }
        XCTAssertTrue(app.buttons["news.channel.headline"].isSelected)

        let headline = app.descendants(matching: .any)["news.row.headline.0"]
        XCTAssertTrue(headline.waitForExistence(timeout: 4))
        XCTAssertTrue(headline.label.contains("fixture 1"))
        XCTAssertTrue((headline.value as? String ?? "").contains("Headlines"))
        XCTAssertTrue((headline.value as? String ?? "").contains("Fixture"))

        app.buttons["news.channel.flash"].tap()
        XCTAssertFalse(headline.exists, "Changing channels must immediately clear the old visible feed")
        let flash = app.descendants(matching: .any)["news.row.flash.0"]
        XCTAssertTrue(flash.waitForExistence(timeout: 4))
        XCTAssertTrue((flash.value as? String ?? "").contains("Live"))

        let loadMore = app.buttons["news.loadMore"]
        let list = app.scrollViews["news.list"]
        _ = reveal(loadMore, bySwiping: list, direction: .up, attempts: 12)
        XCTAssertTrue(loadMore.waitForExistence(timeout: 2))
        loadMore.tap()
        XCTAssertTrue(app.descendants(matching: .any)["news.row.flash.30"].waitForExistence(timeout: 4))
    }

    func testMarketsRedesignSwitchesScopesAndRankingsAndOpensAQuote() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        app.buttons["tab.markets"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.root.markets"].waitForExistence(timeout: 8))

        let aShare = app.buttons["market.scope.shsz"]
        let hongKong = app.buttons["market.scope.hk"]
        let unitedStates = app.buttons["market.scope.us"]
        XCTAssertTrue(aShare.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["market.scope.board"].exists)
        XCTAssertTrue(hongKong.exists)
        XCTAssertTrue(unitedStates.exists)
        XCTAssertTrue(aShare.isSelected)

        XCTAssertTrue(app.descendants(matching: .any)["market.index.sh.000001"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["market.index.sz.399001"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["market.index.sz.399006"].exists)

        app.descendants(matching: .any)["market.index.sh.000001"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 4))
        let marketsRoot = app.descendants(matching: .any)["header.root.markets"]
        edgeSwipeBack(in: app, until: marketsRoot)
        XCTAssertTrue(marketsRoot.waitForExistence(timeout: 4))

        let rankingChips = ["gainers", "losers", "changeAmount", "volume", "amount", "turnover"]
        for chip in rankingChips {
            XCTAssertTrue(app.buttons["market.ranking.\(chip)"].exists, "Missing ranking chip: \(chip)")
        }
        app.buttons["market.ranking.volume"].tap()
        XCTAssertTrue(app.buttons["market.ranking.volume"].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["market.ranking.table.header"].exists)

        let aShareRow = app.descendants(matching: .any)["market.ranking.row.sz.000001"]
        XCTAssertTrue(aShareRow.waitForExistence(timeout: 4))
        XCTAssertTrue(aShareRow.label.contains("01"))
        XCTAssertTrue(aShareRow.label.contains("Ping An Bank"))
        XCTAssertFalse((aShareRow.value as? String ?? "").isEmpty)
        let rankingTable = app.collectionViews.firstMatch
        for _ in 0..<3 {
            rankingTable.swipeUp()
            rankingTable.swipeDown()
        }
        XCTAssertTrue(aShareRow.exists, "Repeated fixture scrolling must preserve the reused ranking table")

        hongKong.tap()
        XCTAssertTrue(hongKong.isSelected)
        XCTAssertFalse(aShare.isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["market.index.hk.HSI"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["market.ranking.row.hk.00700"].waitForExistence(timeout: 4))

        unitedStates.tap()
        XCTAssertTrue(unitedStates.isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["market.index.us.DJI"].waitForExistence(timeout: 4))
        let apple = app.descendants(matching: .any)["market.ranking.row.us.AAPL"]
        XCTAssertTrue(apple.waitForExistence(timeout: 4))
        apple.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 4))
    }

    func testMarketsBoardChipsOpenDenseBoardAndConstituentTables() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        app.buttons["tab.markets"].tap()
        let boardScope = app.buttons["market.scope.board"]
        XCTAssertTrue(boardScope.waitForExistence(timeout: 8))
        boardScope.tap()
        XCTAssertTrue(boardScope.isSelected)

        let industry = app.buttons["market.board.kind.industry"]
        let concept = app.buttons["market.board.kind.concept"]
        let region = app.buttons["market.board.kind.region"]
        XCTAssertTrue(industry.waitForExistence(timeout: 3))
        XCTAssertTrue(concept.exists)
        XCTAssertTrue(region.exists)
        XCTAssertTrue(industry.isSelected)
        concept.tap()
        XCTAssertTrue(concept.isSelected)
        XCTAssertFalse(industry.isSelected)
        region.tap()
        XCTAssertTrue(region.isSelected)

        XCTAssertTrue(app.descendants(matching: .any)["market.board.table.header"].exists)
        let board = app.descendants(matching: .any)["market.board.row.BK0475"]
        XCTAssertTrue(board.waitForExistence(timeout: 4))
        XCTAssertTrue(board.label.contains("Fixture Industry"))
        XCTAssertTrue(board.label.contains("Ping An Bank"))
        XCTAssertTrue((board.value as? String ?? "").contains("+2.50%"))

        let table = app.collectionViews.firstMatch
        for _ in 0..<3 {
            table.swipeUp()
            table.swipeDown()
        }
        XCTAssertTrue(board.exists, "Repeated fixture scrolling must preserve the reused board table")

        board.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.board-detail"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["market.board.detail.table.header"].exists)
        let constituent = app.descendants(matching: .any)["market.board.stock.sz.000001"]
        XCTAssertTrue(constituent.waitForExistence(timeout: 4))
        constituent.tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 4))
    }

    func testHomeHeroSparklinesLazyBreadthWatchlistAndNewswireAreObservable() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launch()

        let deferredWatchlistSparkline = app.descendants(matching: .any)["home.watchlist.sparkline.sz.399001"]
        XCTAssertFalse(
            deferredWatchlistSparkline.exists,
            "An off-screen row must not create a line before its visible lifecycle starts"
        )
        XCTAssertTrue(app.descendants(matching: .any)["home.hero.sh.000001"].waitForExistence(timeout: 8))
        let heroSparkline = app.descendants(matching: .any)["sparkline.sh.000001"]
        XCTAssertTrue(heroSparkline.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["sparkline.zero.sh.000001"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["home.secondary.sz.399001"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["home.secondary.sz.399006"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["home.launcher"].exists)

        let breadth = app.descendants(matching: .any)["home.breadth.state"]
        XCTAssertTrue(revealForCoordinateTap(breadth, bySwiping: app, direction: .up))
        let breadthRequested = NSPredicate(format: "value == %@", "Load failed")
        let breadthExpectation = XCTNSPredicateExpectation(predicate: breadthRequested, object: breadth)
        XCTAssertEqual(
            XCTWaiter.wait(for: [breadthExpectation], timeout: 5),
            .completed,
            "Approaching the breadth section must issue its deferred Repository request"
        )

        let watchlistPreview = app.descendants(matching: .any)["home.watchlist.preview"]
        XCTAssertTrue(revealForCoordinateTap(watchlistPreview, bySwiping: app, direction: .up))
        XCTAssertTrue(app.descendants(matching: .any)["home.watchlist.more"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["home.news.more"].exists)
    }

    func testSmartAnalysisAPIKeySheetJourneyResetsDraftAfterSave() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-finance.agent.settings.providerKind", "generic",
            "-finance.agent.settings.baseURL", "https://127.0.0.1:1",
        ]
        app.launch()
        addTeardownBlock { [app] in
            let openSheet = app.descendants(matching: .any)["settings.sheet.smart-analysis.api-key"]
            if openSheet.exists { openSheet.swipeDown() }
            let leftover = app.buttons["settings.row.smart-analysis.api-key.delete"]
            if leftover.exists { leftover.tap() }
        }

        let settings = app.buttons["tab.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()

        let settingsList = app.scrollViews["settings.list"]
        XCTAssertTrue(settingsList.waitForExistence(timeout: 5))
        let smartAnalysis = app.buttons["settings.row.smart-analysis"]
        XCTAssertTrue(
            revealForCoordinateTap(smartAnalysis, bySwiping: settingsList, direction: .up),
            "Smart Analysis must remain reachable from Settings"
        )
        smartAnalysis.tap()

        XCTAssertTrue(app.descendants(matching: .any)["header.detail.smart-analysis"].waitForExistence(timeout: 4))
        let keyRow = app.buttons["settings.row.smart-analysis.api-key"]
        XCTAssertTrue(keyRow.waitForExistence(timeout: 3))
        keyRow.tap()

        let sheet = app.descendants(matching: .any)["settings.sheet.smart-analysis.api-key"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 4))
        let provider = app.descendants(matching: .any)["settings.label.smart-analysis.api-key.provider"]
        XCTAssertTrue(provider.exists)
        let providerValue = String(describing: provider.value ?? "")
        XCTAssertTrue(
            provider.label.localizedCaseInsensitiveContains("Custom")
                || providerValue.localizedCaseInsensitiveContains("Custom"),
            "Launch arguments must select the generic provider: \(provider.label) \(providerValue)"
        )
        XCTAssertTrue(app.descendants(matching: .any)["settings.note.smart-analysis.api-key.sheet-footnote"].exists)

        let field = app.descendants(matching: .any)["settings.field.smart-analysis.api-key.draft"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        let secret = "sk-ticket05-reopen-\(UUID().uuidString)"
        field.typeText(secret)

        if app.keyboards.element.exists {
            let done = app.keyboards.buttons["done"]
            let returnKey = app.keyboards.buttons["return"]
            if done.exists {
                done.tap()
            } else if returnKey.exists {
                returnKey.tap()
            } else {
                app.descendants(matching: .any)["settings.label.smart-analysis.api-key.provider"].tap()
            }
        }

        let test = app.buttons["settings.button.smart-analysis.api-key.test"]
        XCTAssertTrue(waitForHittable(test, timeout: 4))
        XCTAssertTrue(test.isEnabled)
        test.tap()

        let status = app.descendants(matching: .any)["settings.status.smart-analysis.api-key.test"]
        XCTAssertTrue(
            status.waitForExistence(timeout: 20),
            "Testing must finish with a visible status before save"
        )

        let save = app.buttons["settings.button.smart-analysis.api-key.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        XCTAssertTrue(save.isEnabled)
        save.tap()

        XCTAssertTrue(keyRow.waitForExistence(timeout: 4))
        XCTAssertFalse(sheet.exists)

        keyRow.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 4))
        let reopened = app.descendants(matching: .any)["settings.field.smart-analysis.api-key.draft"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 3))
        assertDraftFieldIsEmpty(reopened, secret: secret)
        let saveAgain = app.buttons["settings.button.smart-analysis.api-key.save"]
        XCTAssertTrue(saveAgain.exists)
        XCTAssertFalse(saveAgain.isEnabled)

        let reveal = app.buttons["settings.button.smart-analysis.api-key.reveal"]
        XCTAssertTrue(reveal.exists)
        reveal.tap()
        let revealed = app.textFields["settings.field.smart-analysis.api-key.draft"]
        XCTAssertTrue(revealed.waitForExistence(timeout: 3))
        assertDraftFieldIsEmpty(revealed, secret: secret)
        XCTAssertFalse(saveAgain.isEnabled)

        sheet.swipeDown()
        if sheet.exists { sheet.swipeDown() }
        XCTAssertTrue(keyRow.waitForExistence(timeout: 4))
        XCTAssertFalse(sheet.exists)

        let delete = app.buttons["settings.row.smart-analysis.api-key.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 4))
        delete.tap()
        let deleteGone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: delete
        )
        XCTAssertEqual(XCTWaiter.wait(for: [deleteGone], timeout: 4), .completed)
    }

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

    func testAgentConversationBasisDisclosureExpandsAndScrollsWideTableInsideContainer() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000001"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        let page = app.descendants(matching: .any)["agent.conversation.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12)
        )

        let disclosure = app.descendants(matching: .any)["agent.basis.disclosure"].firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 8))
        XCTAssertTrue(
            revealForCoordinateTap(disclosure, bySwiping: page, direction: .up, attempts: 8),
            "The collapsed basis control must be reachable without a page-wide table"
        )
        XCTAssertGreaterThanOrEqual(disclosure.frame.height, 43.5)
        XCTAssertFalse(
            app.descendants(matching: .any)["agent.basis.geometry"].exists,
            "Geometry table must stay collapsed until the basis section is opened"
        )

        tapCenter(of: disclosure)
        let geometry = app.descendants(matching: .any)["agent.basis.geometry"].firstMatch
        XCTAssertTrue(geometry.waitForExistence(timeout: 8), "Expanded basis must show the geometry table")
        for identifier in [
            "agent.basis.kline",
            "agent.basis.structure",
            "agent.basis.program-nodes",
            "agent.basis.stage1-trace",
            "agent.basis.stage2-trace",
        ] {
            XCTAssertTrue(
                app.descendants(matching: .any)[identifier].firstMatch.waitForExistence(timeout: 3),
                "Expanded basis must expose \(identifier)"
            )
        }

        XCTAssertTrue(revealForCoordinateTap(geometry, bySwiping: page, direction: .up, attempts: 8))
        let pageWidth = page.frame.width
        let windowWidth = app.windows.firstMatch.frame.width
        XCTAssertEqual(pageWidth, windowWidth, accuracy: 1, "The conversation page must not grow wider than the window")

        let disclosureX = disclosure.frame.minX
        let seqHeader = app.descendants(matching: .any)["agent.basis.geometry.col.seq"].firstMatch
        XCTAssertTrue(seqHeader.waitForExistence(timeout: 2))
        let seqX = seqHeader.frame.minX

        geometry.swipeLeft()
        XCTAssertTrue(page.waitForExistence(timeout: 2), "A table swipe must keep the conversation destination")
        XCTAssertEqual(page.frame.width, pageWidth, accuracy: 1)
        XCTAssertEqual(page.frame.width, windowWidth, accuracy: 1)
        XCTAssertEqual(disclosure.frame.minX, disclosureX, accuracy: 1, "Swiping the table must not pan the page")
        XCTAssertTrue(seqHeader.exists)
        XCTAssertLessThan(
            seqHeader.frame.minX,
            seqX,
            "The wide table must scroll horizontally inside its own container"
        )
    }

    func testAgentConversationExposesFollowUpChipsAndInput() {
        let app = launchPaperAgentJourney()
        openPaperAgent(in: app)
        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        let page = app.descendants(matching: .any)["agent.conversation.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 12)
        )

        let input = app.textFields["agent.followup.input"]
        XCTAssertTrue(
            input.waitForExistence(timeout: 4) || revealForCoordinateTap(input, bySwiping: page, direction: .up, attempts: 8),
            "Conclusion must expose the follow-up input"
        )
        for identifier in [
            "agent.followup.chip.direction",
            "agent.followup.chip.invalidation",
            "agent.followup.chip.peers",
            "agent.followup.chip.geometry",
        ] {
            let chip = app.buttons[identifier]
            XCTAssertTrue(
                chip.waitForExistence(timeout: 3)
                    || revealForCoordinateTap(chip, bySwiping: page, direction: .up, attempts: 8),
                "Conclusion must expose \(identifier)"
            )
        }
    }

    func testFollowUpJourneySendsFreeTextAndSuggestionSerially() {
        let app = launchPaperAgentJourney()
        openPaperAgent(in: app)
        app.buttons["agent.code.shortcut.000001"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            app.buttons["agent.confirm.accept"].tap()
        }

        let page = app.descendants(matching: .any)["agent.conversation.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 16))
        let input = followUpInput(in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForEnabled(input, timeout: 4))

        input.tap()
        input.typeText("请说明方向依据")
        let send = app.buttons["agent.followup.send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()

        let firstUser = app.descendants(matching: .any)["agent.followup.user-bubble.turn-1"]
        XCTAssertTrue(firstUser.waitForExistence(timeout: 4), "Free text must render as a user bubble")
        XCTAssertGreaterThanOrEqual(firstUser.frame.maxX, page.frame.maxX - 20, "User bubble must trail on the right")
        XCTAssertLessThanOrEqual(firstUser.frame.width, 302, "User bubble must stay width-constrained")
        XCTAssertTrue(waitForDisabled(input, timeout: 2), "Composer must be disabled while follow-up streams")
        XCTAssertTrue(waitForDisabled(send, timeout: 2))
        let firstAssistant = app.descendants(matching: .any)["agent.followup.assistant-message.turn-1"]
        XCTAssertTrue(firstAssistant.waitForExistence(timeout: 8), "Fixture must provide an assistant reply")
        XCTAssertLessThan(firstAssistant.frame.midX, page.frame.midX + 24, "Assistant reply must lead on the left")

        let directionChip = app.buttons["agent.followup.chip.direction"]
        // The composer keeps focus after the first send, so dismiss the keyboard
        // before asking the outer scroll view to realize the chip grid.  Do not
        // tap the software keyboard's localized Send key: on iOS 26.5 the key
        // can be reported as existing but is not hittable while the keyboard is
        // scrolling it into view (kAXErrorCannotComplete).  Tapping the stable,
        // visible conversation surface resigns the field without bypassing the
        // real typed-send interaction above.
        if app.keyboards.element.exists {
            let surface = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            surface.tap()
        }
        for _ in 0..<10 {
            if directionChip.exists && directionChip.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(waitForHittable(directionChip, timeout: 3), "Unsent suggestion must return after streaming")
        directionChip.tap()
        let secondUser = app.descendants(matching: .any)["agent.followup.user-bubble.turn-2"]
        XCTAssertTrue(secondUser.waitForExistence(timeout: 4), "Suggestion must use the user bubble renderer")
        XCTAssertGreaterThanOrEqual(secondUser.frame.maxX, page.frame.maxX - 20)
        XCTAssertLessThanOrEqual(secondUser.frame.width, 302, "Suggested user bubble must stay width-constrained")
        XCTAssertFalse(directionChip.exists, "Consumed suggestion must disappear")
        XCTAssertFalse(input.isEnabled)
        XCTAssertTrue(app.descendants(matching: .any)["agent.followup.assistant-message.turn-2"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["agent.followup.chip.invalidation"].waitForExistence(timeout: 3))
    }

    func testFollowUpNetworkFailureKeepsQuestionAndOffersRetryOnly() {
        let app = launchFollowUpFailureJourney("network")
        let error = app.descendants(matching: .any)["agent.followup.error.turn-1"]
        XCTAssertTrue(error.waitForExistence(timeout: 6))
        XCTAssertTrue(error.label.localizedCaseInsensitiveContains("follow-up request"))
        XCTAssertTrue(app.buttons["agent.followup.retry.turn-1"].exists)
        XCTAssertFalse(app.buttons["agent.followup.settings.turn-1"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["agent.followup.user-bubble.turn-1"].exists)
    }

    func testFollowUpAuthenticationFailureRoutesToSettingsWithoutRetry() {
        let app = launchFollowUpFailureJourney("authentication")
        let error = app.descendants(matching: .any)["agent.followup.error.turn-1"]
        XCTAssertTrue(error.waitForExistence(timeout: 6))
        XCTAssertTrue(error.label.localizedCaseInsensitiveContains("authentication"))
        XCTAssertTrue(app.buttons["agent.followup.settings.turn-1"].exists)
        XCTAssertFalse(app.buttons["agent.followup.retry.turn-1"].exists)
    }

    func testFollowUpUnrecoverableFailureExplainsNextStepWithoutAction() {
        let app = launchFollowUpFailureJourney("unrecoverable")
        let error = app.descendants(matching: .any)["agent.followup.error.turn-1"]
        XCTAssertTrue(error.waitForExistence(timeout: 6))
        XCTAssertTrue(error.label.localizedCaseInsensitiveContains("token budget"))
        XCTAssertFalse(app.buttons["agent.followup.retry.turn-1"].exists)
        XCTAssertFalse(app.buttons["agent.followup.settings.turn-1"].exists)
    }

    func testEmptyBarsFailureKeepsFollowUpComposerDisabled() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000002"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.blocked"].waitForExistence(timeout: 8))
        let input = followUpInput(in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 4), "Failure path must still reserve the composer")
        XCTAssertFalse(input.isEnabled, "Follow-up must stay disabled without a base diagnosis")
        XCTAssertFalse(app.buttons["agent.followup.send"].isEnabled)
        XCTAssertFalse(
            app.buttons["agent.followup.chip.peers"].waitForExistence(timeout: 1.5),
            "Empty-bar failure must not expose follow-up chips"
        )
    }

    func testPartialBarsCompleteLocallyAndSkipBothModelStages() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000019"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8), "Partial-bar fixture must expose the Agent entry")
        capsule.tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))

        let daily = app.descendants(matching: .any)["agent.pipeline.dailyKline"]
        let local = app.descendants(matching: .any)["agent.pipeline.localFeatures"]
        let stage1 = app.descendants(matching: .any)["agent.pipeline.stage1"]
        let stage2 = app.descendants(matching: .any)["agent.pipeline.stage2"]
        XCTAssertTrue(daily.waitForExistence(timeout: 8))
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        XCTAssertTrue(stage1.waitForExistence(timeout: 8))
        XCTAssertTrue(stage2.waitForExistence(timeout: 8))

        let dailySpoken = "\(daily.label) \(daily.value ?? "")"
        let localSpoken = "\(local.label) \(local.value ?? "")"
        let stage1Spoken = "\(stage1.label) \(stage1.value ?? "")"
        let stage2Spoken = "\(stage2.label) \(stage2.value ?? "")"
        XCTAssertTrue(dailySpoken.contains("12") && dailySpoken.localizedCaseInsensitiveContains("bar"))
        XCTAssertTrue(localSpoken.localizedCaseInsensitiveContains("Partially complete"))
        XCTAssertTrue(stage1Spoken.localizedCaseInsensitiveContains("Skipped"))
        XCTAssertTrue(stage2Spoken.localizedCaseInsensitiveContains("Skipped"))
        XCTAssertFalse(localSpoken.localizedCaseInsensitiveContains("Failed"))
        XCTAssertFalse(stage1Spoken.localizedCaseInsensitiveContains("Failed"))
        XCTAssertFalse(stage2Spoken.localizedCaseInsensitiveContains("Failed"))

        // Below the model minimum, the run continues on available bars and
        // the amber quality-diagnostic block must surface the continuation.
        let quality = app.descendants(matching: .any)["agent.summary.quality-diagnostic"]
        XCTAssertTrue(quality.waitForExistence(timeout: 5), "A continued run must disclose its data-quality diagnostics")
        XCTAssertTrue(
            quality.label.localizedCaseInsensitiveContains("12"),
            "The quality disclosure must carry the closed-bar count: \(quality.label)"
        )

        XCTAssertFalse(
            app.descendants(matching: .any)["agent.conversation.blocked"].exists,
            "Partial local analysis must not render a red technical-failure message"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["agent.conversation.diagnosis"].exists,
            "Skipping both model stages must leave no model diagnosis"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["agent.conversation.stream"].exists,
            "Skipping both model stages must make zero model calls"
        )
        let input = followUpInput(in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        XCTAssertFalse(input.isEnabled, "A partial local-only result cannot enable follow-up")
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

    func testStageOneWaitPipelineShowsWatchAndSkipDetails() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000858"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.page"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["agent.noplan.card"].waitForExistence(timeout: 12))
        let stage1 = app.descendants(matching: .any)["agent.pipeline.stage1"]
        let stage2 = app.descendants(matching: .any)["agent.pipeline.stage2"]
        XCTAssertTrue(stage1.waitForExistence(timeout: 3))
        XCTAssertTrue(stage2.waitForExistence(timeout: 3))
        let stage1Spoken = "\(stage1.label) \(stage1.value ?? "")"
        let stage2Spoken = "\(stage2.label) \(stage2.value ?? "")"
        XCTAssertTrue(
            stage1Spoken.contains("建议观望")
                || stage1Spoken.localizedCaseInsensitiveContains("Watch and wait"),
            "Stage 1 wait must show watch-and-wait detail: \(stage1Spoken)"
        )
        XCTAssertTrue(
            stage2Spoken.contains("已跳过")
                || stage2Spoken.localizedCaseInsensitiveContains("Skipped"),
            "Stage 2 must show skipped, not a transport failure: \(stage2Spoken)"
        )
        XCTAssertFalse(
            stage2Spoken.contains("失败") || stage2Spoken.localizedCaseInsensitiveContains("Failed"),
            "Stage-1 wait must not paint stage 2 as failed: \(stage2Spoken)"
        )
        let input = followUpInput(in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForEnabled(input, timeout: 4), "Stage-1 No-Plan must enable follow-up")
    }

    func testAnalysisPipelineShowsFiveStepsAndDisablesComposerDuringRun() {
        let app = launchPaperAgentJourney(holdAnalysis: true)
        openPaperAgent(in: app)
        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        let page = app.descendants(matching: .any)["agent.conversation.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let input = followUpInput(in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 3), "Composer must occupy space before the conclusion arrives")
        XCTAssertFalse(input.isEnabled, "Composer must stay disabled while analysis is in flight")
        let send = app.buttons["agent.followup.send"]
        XCTAssertTrue(send.exists)
        XCTAssertFalse(send.isEnabled)
        assertMinimumTouchTarget(send)

        let headerTitle = app.descendants(matching: .any)["header.detail.agent-conversation.title"]
        let headerSubtitle = app.descendants(matching: .any)["header.detail.agent-conversation.subtitle"]
        XCTAssertTrue(headerTitle.waitForExistence(timeout: 3))
        XCTAssertTrue(headerSubtitle.waitForExistence(timeout: 3))
        XCTAssertFalse(headerTitle.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertTrue(
            headerSubtitle.label.contains("SZ"),
            "English header subtitle must show the localized market code: \(headerSubtitle.label)"
        )
        XCTAssertTrue(
            headerSubtitle.label.contains("000001"),
            "Header subtitle must show the live code: \(headerSubtitle.label)"
        )
        XCTAssertTrue(app.descendants(matching: .any)["agent.pipeline"].waitForExistence(timeout: 3))
        let model = app.descendants(matching: .any)["agent.pipeline.model"]
        XCTAssertTrue(model.waitForExistence(timeout: 3))
        XCTAssertFalse(model.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertTrue(
            headerSubtitle.label.contains(model.label),
            "Header subtitle must show the configured model: \(headerSubtitle.label), model row: \(model.label)"
        )

        for step in ["configuration", "dailyKline", "localFeatures", "stage1", "stage2"] {
            let row = app.descendants(matching: .any)["agent.pipeline.\(step)"]
            XCTAssertTrue(row.waitForExistence(timeout: 4), "Pipeline must expose \(step)")
            let spoken = "\(row.label) \(row.value ?? "")"
            XCTAssertFalse(spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(step) needs a spoken state")
        }

        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 16)
        )
        XCTAssertTrue(waitForEnabled(input, timeout: 6), "Composer must enable after a base diagnosis")
        for step in ["configuration", "dailyKline", "localFeatures", "stage1", "stage2"] {
            let row = app.descendants(matching: .any)["agent.pipeline.\(step)"]
            let spoken = "\(row.label) \(row.value ?? "")"
            XCTAssertTrue(
                spoken.localizedCaseInsensitiveContains("Completed")
                    || spoken.contains("完成")
                    || spoken.localizedCaseInsensitiveContains("bar"),
                "Finished \(step) must expose a completed/detail label: \(spoken)"
            )
        }
    }

    func testDeterministicSummaryIdentifiersStayVisibleBeforeAndAfterCompletion() {
        let app = launchPaperAgentJourney(holdAnalysis: true)
        openPaperAgent(in: app)
        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        let summary = app.descendants(matching: .any)["agent.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        let window = app.windows.firstMatch
        XCTAssertLessThanOrEqual(summary.frame.maxX, window.frame.maxX + 1)
        XCTAssertLessThanOrEqual(summary.frame.minX, window.frame.maxX)
        for kind in [
            "currentPrice", "ema20", "atr14", "rangeHigh", "rangeLow",
            "closePosition", "rangeWidthAtr", "distanceToHighAtr", "distanceToLowAtr",
        ] {
            let metric = app.descendants(matching: .any)["agent.summary.metric.\(kind)"]
            XCTAssertTrue(metric.waitForExistence(timeout: 3), "Missing summary metric identifier \(kind)")
            XCTAssertLessThanOrEqual(metric.frame.maxX, window.frame.maxX + 1)
        }
        let tags = app.descendants(matching: .any)["agent.summary.feature-tags"]
        XCTAssertTrue(tags.exists)
        let tagIdentifiers = [
            "zone", "swing_structure", "hl_count", "barbwire", "breakout_events",
        ]
        for (index, source) in tagIdentifiers.enumerated() {
            let tagIndex = source == "breakout_events" ? 4 : index
            XCTAssertTrue(
                app.descendants(matching: .any)["agent.summary.tag.\(source).\(tagIndex)"].exists,
                "Missing feature tag identifier for \(source)"
            )
        }

        let conclusion = app.descendants(matching: .any)["agent.conversation.conclusion"]
        XCTAssertTrue(conclusion.waitForExistence(timeout: 18))
        XCTAssertTrue(summary.exists, "Summary must remain visible after analysis completion")
        XCTAssertTrue(tags.exists, "Feature tags must remain visible after analysis completion")
        XCTAssertLessThanOrEqual(summary.frame.maxX, window.frame.maxX + 1)
    }

    func testAgentAccessibilityTextSizeKeepsSummaryAndComposerInsideWindow() {
        let app = launchPaperAgentJourney(accessibilityTextSize: true)
        openPaperAgent(in: app)
        let shortcut = app.buttons["agent.code.shortcut.000001"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 4))
        shortcut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()

        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }

        let window = app.windows.firstMatch
        let summary = app.descendants(matching: .any)["agent.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 12))
        XCTAssertLessThanOrEqual(summary.frame.maxX, window.frame.maxX + 1)
        XCTAssertGreaterThanOrEqual(summary.frame.minX, window.frame.minX - 1)
        XCTAssertTrue(summary.label.localizedCaseInsensitiveContains("Local metrics summary"))

        let composer = app.descendants(matching: .any)["agent.followup.composer"]
        let send = app.buttons["agent.followup.send"]
        XCTAssertTrue(composer.waitForExistence(timeout: 4))
        XCTAssertTrue(send.exists)
        XCTAssertLessThanOrEqual(send.frame.maxX, window.frame.maxX + 1)
        XCTAssertGreaterThanOrEqual(send.frame.minX, window.frame.minX - 1)
        assertMinimumTouchTarget(send)
    }

    func testAgentAccessibilityTextSizeKeepsNoPlanAndBasisInsideWindow() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000858"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            app.buttons["agent.confirm.accept"].tap()
        }

        let page = app.descendants(matching: .any)["agent.conversation.page"]
        let noPlan = app.descendants(matching: .any)["agent.noplan.card"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(noPlan.waitForExistence(timeout: 16))
        let window = app.windows.firstMatch
        XCTAssertLessThanOrEqual(noPlan.frame.maxX, window.frame.maxX + 1)
        XCTAssertGreaterThanOrEqual(noPlan.frame.minX, window.frame.minX - 1)

        let disclosure = app.descendants(matching: .any)["agent.basis.disclosure"]
        XCTAssertTrue(
            disclosure.waitForExistence(timeout: 3)
                || revealForCoordinateTap(disclosure, bySwiping: page, direction: .up, attempts: 8)
        )
        XCTAssertLessThanOrEqual(disclosure.frame.maxX, window.frame.maxX + 1)
        XCTAssertGreaterThanOrEqual(disclosure.frame.minX, window.frame.minX - 1)
        disclosure.tap()
        let structure = app.descendants(matching: .any)["agent.basis.structure"]
        XCTAssertTrue(
            structure.waitForExistence(timeout: 3)
                || revealForCoordinateTap(structure, bySwiping: page, direction: .up, attempts: 10)
        )
        XCTAssertLessThanOrEqual(structure.frame.maxX, window.frame.maxX + 1)
        XCTAssertGreaterThanOrEqual(structure.frame.minX, window.frame.minX - 1)
    }

    func testEnglishAgentChromeOverridesChineseDeviceForSummaryAndNoPlanAccessibility() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-appLanguage", "english",
        ]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000858"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            app.buttons["agent.confirm.accept"].tap()
        }

        let summary = app.descendants(matching: .any)["agent.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 16))
        XCTAssertTrue(summary.label.contains("Local metrics summary"), summary.label)
        XCTAssertFalse(summary.label.contains("本地指标摘要"), summary.label)

        let noPlan = app.descendants(matching: .any)["agent.noplan.card"]
        XCTAssertTrue(noPlan.waitForExistence(timeout: 16))
        XCTAssertTrue(noPlan.label.contains("No reference plan"), noPlan.label)
        XCTAssertFalse(noPlan.label.contains("没有参考计划"), noPlan.label)
    }

    func testEnglishAgentFailureAccessibilityOverridesChineseDeviceLocale() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-appLanguage", "english",
        ]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000002"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            app.buttons["agent.confirm.accept"].tap()
        }

        let blocked = app.descendants(matching: .any)["agent.conversation.blocked"]
        XCTAssertTrue(blocked.waitForExistence(timeout: 12))
        XCTAssertTrue(
            blocked.label.localizedCaseInsensitiveContains("No closed")
                || blocked.label.localizedCaseInsensitiveContains("Refresh market data"),
            blocked.label
        )
        XCTAssertFalse(blocked.label.contains("没有可用于分析"), blocked.label)
    }

    private func launchPaperAgentJourney(
        holdAnalysis: Bool = false,
        accessibilityTextSize: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        if accessibilityTextSize {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
            ]
        }
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        if holdAnalysis {
            app.launchEnvironment["UITEST_AGENT_HOLD"] = "1"
        }
        app.launch()
        return app
    }

    private func followUpInput(in app: XCUIApplication) -> XCUIElement {
        let field = app.textFields["agent.followup.input"]
        if field.exists { return field }
        return app.textViews["agent.followup.input"]
    }

    private func launchFollowUpFailureJourney(_ failure: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["UITEST_MARKET_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FIXTURES"] = "1"
        app.launchEnvironment["UITEST_AGENT_FOLLOWUP_FAILURE"] = failure
        app.launchEnvironment["UITEST_DETAIL"] = "sz.000001"
        app.launch()

        let capsule = app.descendants(matching: .any)["header.action.agent.stock"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 8))
        capsule.tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            let accept = app.buttons["agent.confirm.accept"]
            XCTAssertTrue(waitForHittable(accept, timeout: 3))
            accept.tap()
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 16)
        )
        let input = followUpInput(in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForEnabled(input, timeout: 4))
        input.tap()
        input.typeText("Explain the direction")
        let send = app.buttons["agent.followup.send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        return app
    }

    private func assertRootAgentCapsuleOpensCodeInput(
        in app: XCUIApplication,
        tab: String,
        identifier: String
    ) {
        let tabButton = app.buttons["tab.\(tab)"]
        XCTAssertTrue(tabButton.waitForExistence(timeout: 8), "Missing tab \(tab)")
        tabButton.tap()
        let capsule = app.descendants(matching: .any)[identifier]
        XCTAssertTrue(capsule.waitForExistence(timeout: 5), "Missing Agent capsule \(identifier)")
        assertMinimumTouchTarget(capsule)
        capsule.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 5),
            "Capsule \(identifier) must open the code-input page"
        )
        app.buttons["navigation.back"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["header.root.\(tab)"].waitForExistence(timeout: 5),
            "Back from \(identifier) must return to the \(tab) root"
        )
    }

    private func openPaperAgent(in app: XCUIApplication) {
        let paper = app.buttons["tab.paper"]
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        paper.tap()
        let capsule = app.descendants(matching: .any)["header.action.agent.paper"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 5), "Paper trading header must expose the Agent capsule")
        assertMinimumTouchTarget(capsule)
        capsule.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 5))
    }


    private func enterCode000001WithKeypad(in app: XCUIApplication) {
        for digit in ["0", "0", "0", "0", "0", "1"] {
            let key = app.buttons["agent.keypad.digit.\(digit)"]
            XCTAssertTrue(waitForHittable(key, timeout: 3), "Missing keypad digit \(digit)")
            key.tap()
        }
    }


}

private func assertDraftFieldIsEmpty(
    _ field: XCUIElement,
    secret: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let value = String(describing: field.value ?? "")
    let placeholder = field.placeholderValue ?? ""
    XCTAssertFalse(
        placeholder.contains(secret),
        "Placeholder must not contain the typed secret",
        file: file,
        line: line
    )
    XCTAssertTrue(
        value.isEmpty || value == placeholder,
        "Reopened draft must be empty or only the placeholder; value=\(value) placeholder=\(placeholder)",
        file: file,
        line: line
    )
}

private func edgeSwipeBack(
    in app: XCUIApplication,
    until destination: XCUIElement,
    attempts: Int = 2
) {
    let window = app.windows.firstMatch
    for attempt in 0..<attempts {
        // Search's history chips occupy the middle of the screen and can absorb
        // a horizontal drag. Begin on the real left edge above that scroll view.
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.2))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.2))
        start.press(forDuration: 0.05, thenDragTo: end)
        if destination.waitForExistence(timeout: attempt == attempts - 1 ? 0.25 : 1) {
            return
        }
    }
}

private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND hittable == true")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

private func waitForEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND enabled == true")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

private func waitForDisabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND enabled == false")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

private func waitForValue(
    _ element: XCUIElement,
    containing text: String,
    timeout: TimeInterval
) -> Bool {
    let predicate = NSPredicate(format: "value CONTAINS[c] %@", text)
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

private func assertMinimumTouchTarget(
    _ element: XCUIElement,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertTrue(element.exists, "Missing expected control", file: file, line: line)
    XCTAssertGreaterThanOrEqual(element.frame.width, 43.5, file: file, line: line)
    XCTAssertGreaterThanOrEqual(element.frame.height, 43.5, file: file, line: line)
}

private enum SwipeDirection {
    case up
    case down
    case left
}

private func reveal(
    _ element: XCUIElement,
    bySwiping container: XCUIElement,
    direction: SwipeDirection,
    attempts: Int = 8
) -> Bool {
    if waitForHittable(element, timeout: 0.5) { return true }
    for _ in 0..<attempts {
        switch direction {
        case .up: container.swipeUp()
        case .down: container.swipeDown()
        case .left: container.swipeLeft()
        }
        if waitForHittable(element, timeout: 0.75) { return true }
    }
    return false
}

private func scrollToStart(_ container: XCUIElement, attempts: Int = 5) {
    for _ in 0..<attempts { container.swipeDown() }
}

private func revealForCoordinateTap(
    _ element: XCUIElement,
    bySwiping container: XCUIElement,
    direction: SwipeDirection,
    attempts: Int = 8
) -> Bool {
    if waitForVisibleFrame(element, inside: container, timeout: 0.5) { return true }
    for _ in 0..<attempts {
        switch direction {
        case .up: container.swipeUp()
        case .down: container.swipeDown()
        case .left: container.swipeLeft()
        }
        if waitForVisibleFrame(element, inside: container, timeout: 0.75) { return true }
    }
    return false
}

private func waitForVisibleFrame(
    _ element: XCUIElement,
    inside container: XCUIElement,
    timeout: TimeInterval
) -> Bool {
    guard element.waitForExistence(timeout: timeout) else { return false }
    let frame = element.frame
    let visible = frame.intersection(container.frame)
    return !frame.isEmpty
        && visible.width >= frame.width * 0.5
        && visible.height >= frame.height * 0.5
}

private func tapCenter(of element: XCUIElement) {
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
}

/// The detail chart intentionally owns center-screen drags for long-press value
/// inspection. Scroll down the page on the trailing gutter so this journey
/// exercises the vertical viewport without stealing the chart gesture.
private func revealByTrailingEdgeSwipes(
    _ element: XCUIElement,
    in scrollView: XCUIElement,
    attempts: Int = 8
) -> Bool {
    if waitForVisibleFrame(element, inside: scrollView, timeout: 0.5) { return true }
    for _ in 0..<attempts {
        let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.72))
        let end = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.24))
        start.press(forDuration: 0.05, thenDragTo: end)
        if waitForVisibleFrame(element, inside: scrollView, timeout: 0.75) { return true }
    }
    return false
}
