import XCTest
import UIKit

@MainActor
class FinanceUITestCase: XCTestCase {
    func launchPaperAgentJourney(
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

    func followUpInput(in app: XCUIApplication) -> XCUIElement {
        let field = app.textFields["agent.followup.input"]
        if field.exists { return field }
        return app.textViews["agent.followup.input"]
    }

    func launchFollowUpFailureJourney(_ failure: String) -> XCUIApplication {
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

    func assertRootAgentCapsuleOpensCodeInput(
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

    func openPaperAgent(in app: XCUIApplication) {
        let paper = app.buttons["tab.paper"]
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        paper.tap()
        let capsule = app.descendants(matching: .any)["header.action.agent.paper"]
        XCTAssertTrue(capsule.waitForExistence(timeout: 5), "Paper trading header must expose the Agent capsule")
        assertMinimumTouchTarget(capsule)
        capsule.tap()
        XCTAssertTrue(app.descendants(matching: .any)["agent.code.page"].waitForExistence(timeout: 5))
    }

    func enterCode000001WithKeypad(in app: XCUIApplication) {
        for digit in ["0", "0", "0", "0", "0", "1"] {
            let key = app.buttons["agent.keypad.digit.\(digit)"]
            XCTAssertTrue(waitForHittable(key, timeout: 3), "Missing keypad digit \(digit)")
            key.tap()
        }
    }
}

@MainActor
func assertDraftFieldIsEmpty(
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

@MainActor
func edgeSwipeBack(
    in app: XCUIApplication,
    until destination: XCUIElement,
    attempts: Int = 2
) {
    let window = app.windows.firstMatch
    for attempt in 0..<attempts {
        // Search's history chips occupy the middle of the screen and can absorb
        // a horizontal drag. Begin inside the 20pt system edge recognizer zone
        // above that scroll view.
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.012, dy: 0.2))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.2))
        start.press(forDuration: 0.05, thenDragTo: end)
        if destination.waitForExistence(timeout: attempt == attempts - 1 ? 0.5 : 1.5) {
            return
        }
    }
}

@MainActor
func waitForHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND hittable == true")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

@MainActor
func waitForEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND enabled == true")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

@MainActor
func waitForDisabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
    let predicate = NSPredicate(format: "exists == true AND enabled == false")
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

@MainActor
func waitForValue(
    _ element: XCUIElement,
    containing text: String,
    timeout: TimeInterval
) -> Bool {
    let predicate = NSPredicate(format: "value CONTAINS[c] %@", text)
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
}

@MainActor
func assertMinimumTouchTarget(
    _ element: XCUIElement,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertTrue(element.exists, "Missing expected control", file: file, line: line)
    XCTAssertGreaterThanOrEqual(element.frame.width, 43.5, file: file, line: line)
    XCTAssertGreaterThanOrEqual(element.frame.height, 43.5, file: file, line: line)
}

enum SwipeDirection: Sendable {
    case up
    case down
    case left
}

@MainActor
func reveal(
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

@MainActor
func scrollToStart(_ container: XCUIElement, attempts: Int = 3) {
    for _ in 0..<attempts { container.swipeDown() }
}

@MainActor
func revealForCoordinateTap(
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

@MainActor
func waitForVisibleFrame(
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

@MainActor
func tapCenter(of element: XCUIElement) {
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
}

/// The detail chart intentionally owns center-screen drags for long-press value
/// inspection. Scroll down the page on the trailing gutter so this journey
/// exercises the vertical viewport without stealing the chart gesture.
@MainActor
func revealByTrailingEdgeSwipes(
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
