import XCTest

/// Walks the Mac app against canned demo data (`-ui-demo`) and keeps a
/// screenshot of the main window for every sidebar section, an issue, the
/// menu commands and the Settings window. CI uploads them as the
/// `screenshots-macos` artifact.
final class MacTourTests: XCTestCase {
    override func setUp() {
        // Keep going after a miss so one broken screen doesn't hide the rest.
        continueAfterFailure = true
    }

    @MainActor
    func testSignInWindow() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-lastServerURL", "https://api.multica.ai"]
        app.launch()
        let window = app.windows.firstMatch
        // AppKit can restore the closed-window state left by the app unit tests.
        // File > New Window is available even while signed out.
        app.activate()
        if !window.waitForExistence(timeout: 2) {
            app.typeKey("n", modifierFlags: [.command, .shift])
        }
        guard window.waitForExistence(timeout: 10) else {
            keep(XCUIScreen.main.screenshot(), named: "mac-12-sign-in-no-window")
            return XCTFail("Sign-in window did not open")
        }
        let email = app.textFields["sign-in.email"]
        guard email.waitForExistence(timeout: 10) else {
            snapshot(window, named: "mac-12-sign-in-missing")
            return XCTFail("Sign-in email field did not appear")
        }
        XCTAssertEqual(email.placeholderValue, "you@company.com")
        app.typeKey(.tab, modifierFlags: [])
        snapshot(window, named: "mac-12-sign-in")
        XCTAssertLessThanOrEqual(email.frame.width, 400)
        XCTAssertEqual(email.frame.midX, window.frame.midX, accuracy: 24)
        XCTAssertGreaterThan(email.frame.minX - window.frame.minX, 24)
        XCTAssertGreaterThan(window.frame.maxX - email.frame.maxX, 24)
    }

    @MainActor
    func testTourOfMainScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        // The whole screen, without querying the app, in case a query below hangs.
        keep(XCUIScreen.main.screenshot(), named: "mac-00-launch")

        XCTAssertTrue(waitFor(app, "Inbox swipe actions feel sluggish", timeout: 15))
        snapshot(window, named: "mac-01-inbox")

        find(app, "Design the issue detail screen").click()
        XCTAssertTrue(waitFor(app, "ACME-3", timeout: 10))
        snapshot(window, named: "mac-02-issue-detail")

        select(app, "All Issues")
        XCTAssertTrue(waitFor(app, "Realtime reconnect drops events", timeout: 10))
        snapshot(window, named: "mac-03-all-issues")

        select(app, "Urgent bugs")
        XCTAssertTrue(waitFor(app, "Realtime reconnect drops events", timeout: 10))
        snapshot(window, named: "mac-04-saved-view")

        // Go › Search… (⌘K) opens the search sheet with its field focused.
        app.typeKey("k", modifierFlags: .command)
        let searchField = app.sheets.firstMatch.textFields["search-field"]
        if searchField.waitForExistence(timeout: 5) {
            searchField.click()
            // Key by key, like a person: the field must keep focus while
            // results replace the recent searches.
            for character in "Realtime" {
                let focused = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: searchField)
                guard XCTWaiter.wait(for: [focused], timeout: 5) == .completed else {
                    snapshot(app.windows.firstMatch, named: "mac-05-search-focus-failed")
                    return XCTFail("Search field did not acquire keyboard focus")
                }
                searchField.typeText(String(character))
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
            XCTAssertEqual(searchField.value as? String, "Realtime")
            XCTAssertTrue(waitFor(app, "Realtime reconnect drops events", timeout: 10))
            snapshot(app.windows.firstMatch, named: "mac-05-search")
        } else {
            XCTFail("⌘K didn't open search")
        }
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.sheets.firstMatch.waitForNonExistence(timeout: 5))

        select(app, "Mobile launch")
        XCTAssertTrue(waitFor(app, "of 7 issues done", timeout: 10))
        snapshot(window, named: "mac-06-project")

        select(app, "Team")
        XCTAssertTrue(waitFor(app, "Coding Agent", timeout: 10))
        snapshot(window, named: "mac-08-team")

        select(app, "Autopilots")
        XCTAssertTrue(waitFor(app, "Nightly triage", timeout: 10))
        snapshot(window, named: "mac-09-autopilots")

        select(app, "Chat")
        XCTAssertTrue(waitFor(app, "Plan the iPad layout", timeout: 10))
        find(app, "Plan the iPad layout").click()
        XCTAssertTrue(waitFor(app, "How should the iPad layout work?", timeout: 10))
        snapshot(window, named: "mac-07-chat")

        // File › New Issue (⌘N) opens the new-issue sheet.
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5))
        snapshot(window, named: "mac-10-new-issue")
        app.typeKey(.escape, modifierFlags: [])

        // Multica › Settings… (⌘,) opens the Settings window.
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(waitFor(app, "dana@example.com", timeout: 10))
        snapshot(app.windows.firstMatch, named: "mac-11-settings")
    }

    @MainActor
    func testNewChatPicksAnAgent() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()
        app.activate()
        let window = app.windows.firstMatch
        if !window.waitForExistence(timeout: 5) {
            app.typeKey("n", modifierFlags: [.command, .shift])
        }
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        select(app, "Chat")
        XCTAssertTrue(waitFor(app, "Plan the iPad layout", timeout: 15))

        app.buttons["New Chat"].firstMatch.click()
        // The sheet used to collapse to zero height on the Mac, hiding every agent.
        let agent = app.buttons.matching(identifier: "agent-picker.row").firstMatch
        XCTAssertTrue(agent.waitForExistence(timeout: 10), "The agent picker shows no agents")
        XCTAssertTrue(waitFor(app, "Coding Agent"))
        XCTAssertGreaterThan(agent.frame.height, 20)
        snapshot(window, named: "mac-13-new-chat-picker")

        agent.click()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "chat-composer").firstMatch.waitForExistence(timeout: 10),
            "Picking an agent did not open a chat")
        snapshot(window, named: "mac-14-new-chat")
    }

    /// Clicks a sidebar row by its title.
    @MainActor
    private func select(_ app: XCUIApplication, _ title: String) {
        let sidebar = app.outlines.firstMatch
        // A row with a badge has its title as the label and the count as the value.
        let text = sidebar.staticTexts.matching(NSPredicate(format: "value == %@ OR label == %@", title, title)).firstMatch
        if text.waitForExistence(timeout: 5) {
            text.click()
        } else {
            find(app, title).click()
        }
    }

    /// The first element showing `text`. On macOS a text's content is its
    /// value, while buttons and rows carry a label or title, so this looks
    /// at static texts first. Predicates compare strings only: values of
    /// other elements can be numbers, which makes the whole query fail.
    @MainActor
    private func find(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        let staticText = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", text)).firstMatch
        if staticText.exists { return staticText }
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR title CONTAINS %@", text, text)).firstMatch
    }

    /// Waits for `text` to appear anywhere in the app.
    @MainActor
    private func waitFor(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if find(app, text).exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        } while Date() < deadline
        return false
    }

    /// Keeps a screenshot of one window in the result bundle and, when CI sets
    /// `SCREENSHOT_DIR` (via `TEST_RUNNER_SCREENSHOT_DIR`), writes it there.
    @MainActor
    private func snapshot(_ window: XCUIElement, named name: String) {
        keep(window.screenshot(), named: name)
        if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !directory.isEmpty {
            let tree = URL(fileURLWithPath: directory).appendingPathComponent("\(name).txt")
            try? XCUIApplication().debugDescription.write(to: tree, atomically: true, encoding: .utf8)
        }
    }

    @MainActor
    private func keep(_ screenshot: XCUIScreenshot, named name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !directory.isEmpty {
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
    }
}
