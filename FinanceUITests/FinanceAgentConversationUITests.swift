import XCTest
import UIKit

@MainActor
final class FinanceAgentConversationUITests: FinanceUITestCase {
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

    func testConversationRetainsFollowUpAcrossBackNavigationAndReanalyzeResetsSession() {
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
            app.buttons["agent.confirm.accept"].tap()
        }

        let page = app.descendants(matching: .any)["agent.conversation.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 16))

        let directionChip = app.buttons["agent.followup.chip.direction"]
        XCTAssertTrue(
            directionChip.waitForExistence(timeout: 3)
                || revealForCoordinateTap(directionChip, bySwiping: page, direction: .up, attempts: 8)
        )
        directionChip.tap()

        let assistantTurn = app.descendants(matching: .any)["agent.followup.assistant-message.turn-1"]
        XCTAssertTrue(assistantTurn.waitForExistence(timeout: 10))
        let input = followUpInput(in: app)
        XCTAssertTrue(waitForEnabled(input, timeout: 10), "Follow-up stream must seal before navigating back")

        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["header.detail.stock"].waitForExistence(timeout: 5))

        capsule.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 3))
        XCTAssertTrue(
            assistantTurn.waitForExistence(timeout: 2)
                || revealForCoordinateTap(assistantTurn, bySwiping: page, direction: .up, attempts: 6),
            "Returning to AI diagnosis must restore the sealed session and follow-up turns"
        )

        let reanalyze = app.buttons["agent.conversation.reanalyze"]
        XCTAssertTrue(reanalyze.waitForExistence(timeout: 3))
        assertMinimumTouchTarget(reanalyze)
        reanalyze.tap()

        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 16))
        XCTAssertFalse(
            app.descendants(matching: .any)["agent.followup.user-bubble.turn-1"].exists,
            "Explicit re-analyze must discard old follow-up turns and run a fresh session"
        )
    }

    func testAgentHistorySheetInspectsReadOnlyDetailAndDeletesRecord() {
        let app = launchPaperAgentJourney()
        openPaperAgent(in: app)

        app.buttons["agent.code.shortcut.000001"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.match"].waitForExistence(timeout: 5))
        app.buttons["agent.code.continue"].tap()
        let confirmation = app.descendants(matching: .any)["agent.confirm.page"]
        if confirmation.waitForExistence(timeout: 5) {
            app.buttons["agent.confirm.accept"].tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["agent.conversation.conclusion"].waitForExistence(timeout: 16))

        let conversationHistory = app.buttons["agent.conversation.history"]
        XCTAssertTrue(conversationHistory.waitForExistence(timeout: 3))
        assertMinimumTouchTarget(conversationHistory)
        conversationHistory.tap()

        let historyPage = app.descendants(matching: .any)["agent.history.page"]
        XCTAssertTrue(historyPage.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["agent.history.filter.current"].exists)
        XCTAssertTrue(app.buttons["agent.history.filter.all"].exists)

        let firstRow = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'agent.history.row.'"))
            .firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5), "Completed run must appear in durable local history")
        let targetRowIdentifier = firstRow.identifier
        firstRow.tap()

        let detailPage = app.descendants(matching: .any)["agent.history.detail.page"]
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["agent.history.detail.readonly"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["agent.history.detail.comparison"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["agent.history.detail.diagnosis"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["agent.result.card"].exists)

        let deleteButton = app.buttons["agent.history.detail.delete"]
        XCTAssertTrue(
            deleteButton.waitForExistence(timeout: 2)
                || revealForCoordinateTap(deleteButton, bySwiping: detailPage, direction: .up, attempts: 6)
        )
        deleteButton.tap()

        XCTAssertFalse(
            app.buttons[targetRowIdentifier].waitForExistence(timeout: 1.5),
            "Deleted trace record must disappear from history immediately"
        )
    }
}
