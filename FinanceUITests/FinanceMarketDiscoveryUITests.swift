import XCTest
import UIKit

@MainActor
final class FinanceMarketDiscoveryUITests: FinanceUITestCase {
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
}
