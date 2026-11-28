import XCTest

/// Takes the README screenshots from the demo data (`-ui-demo`): the main screens on
/// iPhone in light and dark mode, and on iPad, where lists and detail sit side by side.
/// `scripts/ui-test-devices.sh` turns it on (`README_SCREENSHOTS=1`) for one iPhone
/// and one iPad class; `scripts/update-screenshots.sh` copies the frames into
/// `docs/screenshots/`.
final class ReadmeScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["README_SCREENSHOTS"] == "1",
            "README screenshots are only taken on the screen classes CI picks for them")
        continueAfterFailure = true
    }

    @MainActor
    func testReadmeScreens() {
        // Portrait only: the simulator crops landscape screenshots.
        if UIDevice.current.userInterfaceIdiom == .pad {
            tour(appearance: "light", prefix: "readme-ipad")
        } else {
            tour(appearance: "light", prefix: "readme-light")
            tour(appearance: "dark", prefix: "readme-dark")
        }
    }

    @MainActor
    private func tour(appearance: String, prefix: String) {
        let app = XCUIApplication()
        // Sets the app's own Appearance preference (`@AppStorage("appearance")`)
        // through the arguments domain; the simulator's system setting is unreliable.
        app.launchArguments = ["-ui-demo", "-appearance", appearance]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 15))
        settledSnapshot(app, named: "\(prefix)-1-inbox")

        tap(app, "Design the issue detail screen")
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
        let run = scrollTo(app, "Tighten the property chip spacing")
        XCTAssertTrue(run.waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-2-issue")
        goBackIfStacked(app)

        tapTab(app, "Work")
        tap(app, "All Issues")
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-3-work")
        goBackIfStacked(app)

        scrollTo(app, "Mobile launch")
        tap(app, "Mobile launch")
        XCTAssertTrue(find(app, "of 7 issues done").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-4-project")
        goBackIfStacked(app)

        tapTab(app, "Chat")
        tap(app, "Plan the iPad layout")
        XCTAssertTrue(find(app, "How should the iPad layout work?").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-5-chat")
        goBackIfStacked(app)

        tapTab(app, "Team")
        XCTAssertTrue(find(app, "Coding Agent").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-6-team")

        tapTab(app, "Auto")
        tap(app, "Nightly triage")
        XCTAssertTrue(find(app, "Bug form").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-7-autopilot")
        goBackIfStacked(app)

        tapHittable(app.buttons.matching(NSPredicate(format: "label == 'Account'")), "Account")
        tapHittable(app.buttons.matching(NSPredicate(format: "label == 'Settings'")), "Settings")
        XCTAssertTrue(find(app, "dana@example.com").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-8-settings")
    }

    /// Lets lists and async sections finish laying out before the capture.
    @MainActor
    private func settledSnapshot(_ app: XCUIApplication, named name: String) {
        Thread.sleep(forTimeInterval: 1)
        snapshot(app, named: name)
    }

    /// Pops a pushed screen; on iPad the split view keeps the list on screen and
    /// there is nothing to pop.
    @MainActor
    private func goBackIfStacked(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"]
        if back.waitForExistence(timeout: 2) { back.tap() }
    }

    /// Scrolls until an element below the fold is on screen. Drags on the trailing
    /// side so that in the iPad split view it scrolls the detail column, not the list.
    @MainActor
    @discardableResult
    private func scrollTo(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        let element = find(app, text)
        var attempts = 0
        while !element.isHittable && attempts < 6 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
            start.press(forDuration: 0.05, thenDragTo: end)
            attempts += 1
        }
        return element
    }

    /// Taps the first on-screen element whose label contains `text`.
    @MainActor
    private func tap(_ app: XCUIApplication, _ text: String) {
        XCTAssertTrue(find(app, text).waitForExistence(timeout: 10))
        tapHittable(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)), text)
    }

    /// Taps the first match that can be tapped; iPad keeps hidden, zero-size
    /// copies of some controls ahead of the visible ones.
    @MainActor
    private func tapHittable(_ query: XCUIElementQuery, _ what: String) {
        _ = query.firstMatch.waitForExistence(timeout: 10)
        if let target = query.allElementsBoundByIndex.first(where: { $0.isHittable }) {
            target.tap()
        } else {
            XCTFail("Nothing tappable for \(what)")
        }
    }

    /// Matches any element whose label contains `text`; rows combine their
    /// children into one accessibility element, so exact text lookups miss.
    @MainActor
    private func find(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// iPhone shows a tab bar. On iPad the tabs are buttons in a bar at the top or
    /// cells in the sidebar, and hidden zero-size copies come first, so pick one
    /// that can be tapped.
    @MainActor
    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
            return
        }
        let label = NSPredicate(format: "label == %@", name)
        let candidates =
            app.buttons.matching(label).allElementsBoundByIndex + app.cells.matching(label).allElementsBoundByIndex
        if let target = candidates.first(where: { $0.isHittable }) {
            target.tap()
        } else {
            XCTFail("No tappable tab named \(name)")
        }
    }
}
