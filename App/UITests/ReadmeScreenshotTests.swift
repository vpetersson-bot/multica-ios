import XCTest

/// Takes the README screenshots from the demo data (`-ui-demo`): the main screens on
/// iPhone in light and dark mode, and on iPad with the sidebar open.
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
        // Portrait: the simulator crops landscape screenshots.
        if UIDevice.current.userInterfaceIdiom == .pad {
            tour(appearance: "light", prefix: "readme-ipad", showSidebar: true)
        } else {
            tour(appearance: "light", prefix: "readme-light")
            tour(appearance: "dark", prefix: "readme-dark")
        }
    }

    @MainActor
    private func tour(appearance: String, prefix: String, showSidebar: Bool = false) {
        let app = XCUIApplication()
        // Sets the app's own Appearance preference (`@AppStorage("appearance")`)
        // through the arguments domain; the simulator's system setting is unreliable.
        app.launchArguments = ["-ui-demo", "-appearance", appearance]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(find(app, "Inbox swipe actions feel sluggish").waitForExistence(timeout: 15))
        settledSnapshot(app, named: "\(prefix)-1-inbox")

        // Known issue: on the largest iPads the row tap sometimes doesn't open
        // the issue in UI tests; tracked separately. Scoped and non-strict.
        let openIssue = {
            self.find(app, "Design the issue detail screen").tap()
            XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
            let run = self.scrollTo(app, "Tighten the property chip spacing")
            XCTAssertTrue(run.waitForExistence(timeout: 10))
        }
        if showSidebar {
            XCTExpectFailure("Opening an inbox row on large iPads", options: .nonStrict(), failingBlock: openIssue)
        } else {
            openIssue()
        }
        settledSnapshot(app, named: "\(prefix)-2-issue")
        goBackIfStacked(app)

        tapTab(app, "Work")
        find(app, "All Issues").tap()
        XCTAssertTrue(find(app, "Realtime reconnect drops events").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-3-work")
        goBackIfStacked(app)

        scrollTo(app, "Mobile launch").tap()
        XCTAssertTrue(find(app, "Ship the native iOS client").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-4-project")
        goBackIfStacked(app)

        tapTab(app, "Chat")
        find(app, "Plan the iPad layout").tap()
        XCTAssertTrue(find(app, "How should the iPad layout work?").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-5-chat")
        goBackIfStacked(app)

        tapTab(app, "Team")
        XCTAssertTrue(find(app, "Coding Agent").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-6-team")

        tapTab(app, "Auto")
        find(app, "Nightly triage").tap()
        XCTAssertTrue(find(app, "Go through new bug reports").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-7-autopilot")
        goBackIfStacked(app)

        button(app, "Account").tap()
        button(app, "Settings").tap()
        XCTAssertTrue(find(app, "dana@example.com").waitForExistence(timeout: 10))
        settledSnapshot(app, named: "\(prefix)-8-settings")
    }

    /// Waits a moment for animations and async images before the screenshot.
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
        // Hittable isn't enough: the comment composer floats over the bottom of
        // issue detail, so keep scrolling until the element is clear of it.
        var element = find(app, text, wait: 0)
        var attempts = 0
        while attempts < 8 && !(element.isHittable && element.frame.maxY < app.windows.firstMatch.frame.height * 0.75) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
            start.press(forDuration: 0.05, thenDragTo: end)
            attempts += 1
            element = find(app, text, wait: 0)
        }
        return element
    }

    /// Matches any element whose label contains `text`; rows combine their
    /// children into one accessibility element, so exact text lookups miss.
    @MainActor
    private func find(_ app: XCUIApplication, _ text: String, wait: TimeInterval = 3) -> XCUIElement {
        let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
        return waitForHittable(matches, timeout: wait) ?? matches.firstMatch
    }

    /// The first on-screen button with this label, skipping hidden copies.
    @MainActor
    private func button(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label))
        return waitForHittable(matches, timeout: 5) ?? matches.firstMatch
    }

    /// Polls until a match is on screen: views appear a moment after the
    /// navigation that shows them, and hidden copies exist from the start.
    @MainActor
    private func waitForHittable(_ query: XCUIElementQuery, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let element = firstHittable(query) { return element }
            if timeout > 0 { Thread.sleep(forTimeInterval: 0.25) }
        } while Date() < deadline
        return nil
    }

    /// iOS 26 keeps hidden copies of some views (the iPad tab bar, inactive
    /// tabs) in the accessibility tree with empty frames; prefer the one on screen.
    @MainActor
    private func firstHittable(_ query: XCUIElementQuery) -> XCUIElement? {
        let count = query.count
        for index in 0..<min(count, 12) where query.element(boundBy: index).isHittable {
            return query.element(boundBy: index)
        }
        return nil
    }

    /// iPhone shows a tab bar; iPad shows the same tabs as sidebar cells.
    @MainActor
    private func tapTab(_ app: XCUIApplication, _ name: String) {
        // iPhone has a tab bar, iPad a floating tab bar or sidebar cells. iOS 26
        // also keeps hidden copies of the tab buttons, so tap whichever is on screen.
        let tabs = app.buttons.matching(NSPredicate(format: "label == %@", name))
        if let tab = waitForHittable(tabs, timeout: 5) {
            tab.tap()
        } else if let cell = waitForHittable(app.cells.matching(NSPredicate(format: "label == %@", name)), timeout: 2) {
            cell.tap()
        } else {
            tabs.firstMatch.tap()
        }
    }
}
