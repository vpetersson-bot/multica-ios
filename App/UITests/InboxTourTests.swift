import XCTest

/// The inbox in demo mode: the filter sheet, snoozing a row, and the Snoozed
/// and Archived views.
final class InboxTourTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func testInboxSnoozeArchiveAndFilters() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()

        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 15))

        app.navigationBars.buttons["Filter"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Filter Inbox"].waitForExistence(timeout: 5))
        snapshot(app, named: "20-inbox-filters")
        app.navigationBars["Filter Inbox"].buttons["Done"].tap()

        let row = find(app, "Stripe webhook retries")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        let snooze = app.buttons["Snooze"].firstMatch
        if snooze.waitForExistence(timeout: 5) {
            snooze.tap()
            XCTAssertTrue(app.buttons["Pick a Date & Time…"].waitForExistence(timeout: 5))
            snapshot(app, named: "21-inbox-snooze-choices")
            app.buttons["Pick a Date & Time…"].tap()
            XCTAssertTrue(app.navigationBars["Pick a Date & Time"].waitForExistence(timeout: 5))
            snapshot(app, named: "22-inbox-snooze-picker")
            app.navigationBars["Pick a Date & Time"].buttons["Snooze"].tap()
        }

        app.segmentedControls.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        snapshot(app, named: "23-inbox-snoozed")

        app.segmentedControls.buttons["Archived"].tap()
        XCTAssertTrue(find(app, "Ship sign-in with one-time codes").waitForExistence(timeout: 10))
        snapshot(app, named: "24-inbox-archived")
    }

    @MainActor
    private func find(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
