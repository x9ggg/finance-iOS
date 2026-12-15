import XCTest
import UIKit

@MainActor
final class FinancePaperAndSettingsUITests: FinanceUITestCase {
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
}
