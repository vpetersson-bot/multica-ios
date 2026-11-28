import XCTest

/// Walks the signed-in app against canned demo data (`-ui-demo`) and keeps a
/// screenshot of every main screen. CI uploads them as the `screenshots` artifact.
final class DemoTourTests: XCTestCase {
    override func setUp() {
        // Keep going after a miss so one broken screen doesn't hide the rest.
        continueAfterFailure = true
    }

    @MainActor
    func testTourOfMainScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()

        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 15))
        snapshot(app, named: "01-inbox")

        find(app, "Design the issue detail screen").tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
        snapshot(app, named: "02-issue-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tapTab(app, "Work")
        XCTAssertTrue(find(app, "All Issues").waitForExistence(timeout: 10))
        snapshot(app, named: "03-work")

        find(app, "All Issues").tap()
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        snapshot(app, named: "04-all-issues")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        find(app, "Mobile launch").tap()
        snapshot(app, named: "05-project")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tapTab(app, "Chat")
        XCTAssertTrue(find(app, "Plan the iPad layout").waitForExistence(timeout: 10))
        snapshot(app, named: "06-chat")
        find(app, "Plan the iPad layout").tap()
        XCTAssertTrue(find(app, "How should the iPad layout work?").waitForExistence(timeout: 10))
        snapshot(app, named: "07-conversation")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tapTab(app, "Team")
        XCTAssertTrue(find(app, "Coding Agent").waitForExistence(timeout: 10))
        snapshot(app, named: "08-team")

        tapTab(app, "Auto")
        XCTAssertTrue(find(app, "Nightly triage").waitForExistence(timeout: 10))
        snapshot(app, named: "09-autopilots")

        app.buttons["Account"].firstMatch.tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(find(app, "dana@example.com").waitForExistence(timeout: 10))
        snapshot(app, named: "10-settings")
    }

    /// Matches any element whose label contains `text`; rows combine their
    /// children into one accessibility element, so exact text lookups miss.
    @MainActor
    private func find(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 5) {
            tab.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }
}
