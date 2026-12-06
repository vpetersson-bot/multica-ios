import AppKit
import XCTest

/// Walks the Mac app against canned demo data (`-ui-demo`) and keeps a
/// screenshot of the main window for every sidebar section, an issue, the
/// menu commands and the Settings window. CI uploads them as the
/// `screenshots-macos` artifact.
final class MacTourTests: XCTestCase {
    override func setUp() {
        // Keep going after a miss so one broken screen doesn't hide the rest.
        continueAfterFailure = true
        // Start from no running app: a CI run's accessibility tree once listed
        // elements from three app processes, and the newest launch then
        // couldn't come to the front.
        MainActor.assumeIsolated { Self.quitEveryInstance() }
    }

    override func tearDown() {
        // Quit after every test so the next one never starts while this app is
        // still frontmost with its windows open.
        MainActor.assumeIsolated { Self.quitEveryInstance() }
        super.tearDown()
    }

    /// Terminates the app XCUITest tracks and any other process with its
    /// bundle identifier, then waits until none are left.
    @MainActor
    private static func quitEveryInstance() {
        let app = XCUIApplication()
        if app.state != .notRunning {
            app.terminate()
            _ = app.wait(for: .notRunning, timeout: 10)
        }
        // CI builds use the default bundle identifier (App/project.yml).
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.vpetersson.multica")
            if running.isEmpty { break }
            running.forEach { $0.forceTerminate() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    /// Brings the app to the front and waits until it is, activating once
    /// more if the first request doesn't take.
    @MainActor
    private func bringToFront(_ app: XCUIApplication) {
        guard app.state != .runningForeground else { return }
        app.activate()
        if !app.wait(for: .runningForeground, timeout: 5) {
            app.activate()
            _ = app.wait(for: .runningForeground, timeout: 5)
        }
    }

    /// Clicks once the app is frontmost. A click that fails only because the
    /// app isn't in the foreground (a CI flake) is retried once after
    /// activating; any other failure is reported as usual.
    @MainActor
    private func click(_ element: XCUIElement, in app: XCUIApplication) {
        bringToFront(app)
        let notForeground = Flag()
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { issue in
            guard issue.compactDescription.contains("not foreground") else { return false }
            notForeground.isSet = true
            return true
        }
        XCTExpectFailure("The app may briefly lose the foreground on CI", options: options) {
            element.click()
        }
        if notForeground.isSet {
            app.activate()
            _ = app.wait(for: .runningForeground, timeout: 5)
            element.click()
        }
    }

    /// Named to run first (XCTest orders methods alphabetically). After another
    /// test, the relaunched app's accessibility tree can still describe that
    /// test's last window, a chat titled "Plan the iPad layout", while the
    /// screen shows the sign-in form, so the email field query finds nothing.
    @MainActor
    func test0SignInWindow() {
        var app = launchSignedOut()
        guard var window = launchWindow(of: app, screenshotName: "mac-12-sign-in-no-window") else { return }
        var email = app.textFields["sign-in.email"]
        if !email.waitForExistence(timeout: 10) {
            // Relaunch once to get a fresh accessibility tree.
            app.terminate()
            app = launchSignedOut()
            guard let relaunched = launchWindow(of: app, screenshotName: "mac-12-sign-in-no-window") else { return }
            window = relaunched
            email = app.textFields["sign-in.email"]
        }
        guard email.waitForExistence(timeout: 10) else {
            snapshot(window, named: "mac-12-sign-in-missing")
            return XCTFail("Sign-in email field did not appear")
        }
        XCTAssertEqual(email.placeholderValue, "you@company.com")
        // No key events here: sending Tab to clear the focus ring for the
        // screenshot intermittently failed with "not foreground" on CI even
        // right after the app reported running in the foreground.
        let field = email.frame
        let frame = window.frame
        snapshot(window, named: "mac-12-sign-in")
        XCTAssertLessThanOrEqual(field.width, 400)
        XCTAssertEqual(field.midX, frame.midX, accuracy: 24)
        XCTAssertGreaterThan(field.minX - frame.minX, 24)
        XCTAssertGreaterThan(frame.maxX - field.maxX, 24)
    }

    @MainActor
    func testTourOfMainScreens() {
        let app = launchDemo()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        // The whole screen, without querying the app, in case a query below hangs.
        keep(XCUIScreen.main.screenshot(), named: "mac-00-launch")

        XCTAssertTrue(waitFor(app, "Inbox swipe actions feel sluggish", timeout: 15))
        snapshot(window, named: "mac-01-inbox")

        click(find(app, "Design the issue detail screen"), in: app)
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
            click(searchField, in: app)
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
        click(find(app, "Plan the iPad layout"), in: app)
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
    func testNavigationAcrossSectionsAndDeepLinks() {
        continueAfterFailure = false
        let app = launchDemo()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(waitFor(app, "Inbox swipe actions feel sluggish", timeout: 15))
        click(find(app, "Inbox swipe actions feel sluggish"), in: app)
        XCTAssertTrue(waitFor(app, "ACME-2"))

        select(app, "All Issues")
        XCTAssertTrue(waitFor(app, "Realtime reconnect drops events"))
        click(find(app, "Realtime reconnect drops events"), in: app)
        XCTAssertTrue(waitFor(app, "ACME-4"))

        select(app, "Chat")
        XCTAssertTrue(waitFor(app, "Plan the iPad layout"))
        click(find(app, "Plan the iPad layout"), in: app)
        XCTAssertTrue(waitFor(app, "How should the iPad layout work?"))

        select(app, "Team")
        XCTAssertTrue(waitFor(app, "Coding Agent"))
        click(find(app, "Coding Agent"), in: app)
        XCTAssertTrue(app.buttons["agent-edit"].waitForExistence(timeout: 10))

        select(app, "Autopilots")
        XCTAssertTrue(waitFor(app, "Nightly triage"))
        click(find(app, "Nightly triage"), in: app)
        XCTAssertTrue(waitFor(app, "Go through new bug reports"))
        // This pushes IssueRoute after AutopilotRoute in the SAME stack.
        let window = app.windows.firstMatch
        snapshot(window, named: "mac-13a-autopilot-detail")
        let run = app.descendants(matching: .any).matching(identifier: "autopilot-run-run1").firstMatch
        // Form rows exist only once scrolled into view, and on the Mac they can
        // report not hittable while visible: scroll the detail column until the
        // row's centre is inside the window, then click that point.
        let detail = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        for _ in 0..<8 {
            if run.exists, window.frame.insetBy(dx: 0, dy: 40).contains(CGPoint(x: run.frame.midX, y: run.frame.midY)) { break }
            detail.scroll(byDeltaX: 0, deltaY: -300)
        }
        guard run.exists, window.frame.contains(CGPoint(x: run.frame.midX, y: run.frame.midY)) else {
            snapshot(window, named: "mac-13b-autopilot-run-missing")
            return XCTFail("Autopilot run never became visible")
        }
        bringToFront(app)
        run.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        XCTAssertTrue(waitFor(app, "ACME-4"))

        // No sleeps between switches: exercise different route types and
        // quick returns to a section whose old stack had pushed a screen.
        let sections = [
            "Inbox", "Chat", "All Issues", "My Work", "Working", "Subscribed",
            "Urgent bugs", "Design the issue detail screen", "Mobile launch",
            "Onboarding revamp", "All Projects", "Team", "Autopilots",
        ]
        for _ in 0..<2 {
            for section in sections {
                select(app, section)
                XCTAssertEqual(app.state, .runningForeground, "Crashed switching to \(section)")
            }
        }
        snapshot(app.windows.firstMatch, named: "mac-13-section-navigation")

        select(app, "Chat")
        XCTAssertTrue(waitFor(app, "Plan the iPad layout"))
        click(find(app, "Plan the iPad layout"), in: app)
        XCTAssertTrue(waitFor(app, "How should the iPad layout work?"))
        app.open(URL(string: "multica://issue/i3")!)
        XCTAssertTrue(waitFor(app, "ACME-3", timeout: 15), "Cross-section deep link did not open its issue")
        XCTAssertEqual(app.state, .runningForeground)
        snapshot(app.windows.firstMatch, named: "mac-14-cross-section-link")
    }

    @MainActor
    func testNewChatPicksAnAgent() {
        let app = launchDemo()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        select(app, "Chat")
        XCTAssertTrue(waitFor(app, "Plan the iPad layout", timeout: 15))

        click(app.buttons["New Chat"].firstMatch, in: app)
        // The sheet used to collapse to zero height on the Mac, hiding every agent.
        let agent = app.buttons.matching(identifier: "agent-picker.row").firstMatch
        XCTAssertTrue(agent.waitForExistence(timeout: 10), "The agent picker shows no agents")
        XCTAssertTrue(waitFor(app, "Coding Agent"))
        XCTAssertGreaterThan(agent.frame.height, 20)
        snapshot(window, named: "mac-15-new-chat-picker")

        click(agent, in: app)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "chat-composer").firstMatch.waitForExistence(timeout: 10),
            "Picking an agent did not open a chat")
        snapshot(window, named: "mac-16-new-chat")
    }

    /// Launches signed in against the demo data and checks its main window.
    @MainActor
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()
        bringToFront(app)
        _ = launchWindow(of: app, screenshotName: "mac-no-window")
        return app
    }

    /// The one main window a cold launch must open, which must also fit
    /// inside the screen's visible frame (CI's display is 1024×768, narrower
    /// than the default window). Fails and keeps a screenshot otherwise.
    @MainActor
    private func launchWindow(of app: XCUIApplication, screenshotName: String) -> XCUIElement? {
        let window = app.windows.firstMatch
        guard window.waitForExistence(timeout: 15) else {
            keep(XCUIScreen.main.screenshot(), named: screenshotName)
            XCTFail("No window opened at launch")
            return nil
        }
        // Give AppKit a moment to finish restoring, so a late second window counts.
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let mainWindows = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "main"))
        XCTAssertEqual(
            mainWindows.count, 1,
            "Expected one main window, found \(app.windows.allElementsBoundByIndex.map(\.identifier))")
        // The Dock's height as seen from the test runner can differ from what the
        // app sees: on CI the runner's NSScreen.visibleFrame was 3 pt shorter
        // (681 vs 684 pt) while the app's window exactly filled the app's own
        // visible frame. So compare against the frame the app reports through
        // its debug.window-frame probe, and only fall back to the runner's view,
        // with a small tolerance, when the probe isn't there.
        let probe = window.descendants(matching: .any).matching(identifier: "debug.window-frame").firstMatch
        let report = probe.exists ? (probe.value as? String ?? "") : ""
        let frame = window.frame
        if let visible = Self.rect(named: "visible", in: report), let screen = Self.rect(named: "screen", in: report) {
            XCTAssertTrue(
                Self.topLeft(visible, in: screen).insetBy(dx: -1, dy: -1).contains(frame),
                "Window frame \(frame) is not inside the app's visible frame; app reports: \(report)")
        } else if let screen = NSScreen.screens.first {
            XCTAssertTrue(
                Self.topLeft(screen.visibleFrame, in: screen.frame).insetBy(dx: -4, dy: -4).contains(frame),
                "Window frame \(frame) is not inside the screen's visible frame (no app probe)")
        }
        return window
    }

    /// AppKit rects have a bottom-left origin on the primary screen; XCUITest
    /// frames a top-left one.
    private static func topLeft(_ rect: CGRect, in screen: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Reads `name {{x, y}, {w, h}}` from the app's debug.window-frame value.
    private static func rect(named name: String, in report: String) -> CGRect? {
        guard let start = report.range(of: name + " {{") else { return nil }
        let rest = report[start.upperBound...]
        guard let end = rest.range(of: "}}") else { return nil }
        let numbers = rest[..<end.lowerBound].split(whereSeparator: { ", {}".contains($0) }).compactMap { Double($0) }
        guard numbers.count == 4 else { return nil }
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    @MainActor
    private func launchSignedOut() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-lastServerURL", "https://api.multica.ai"]
        app.launch()
        bringToFront(app)
        return app
    }

    /// Clicks a sidebar row by its title. Shows the sidebar if it's collapsed,
    /// scrolls the row into view and waits until it can be clicked, so rapid
    /// section switches never click a row that is off-screen.
    @MainActor
    private func select(_ app: XCUIApplication, _ title: String) {
        // Grouped forms are outlines too, so ask for the sidebar by name.
        let sidebar = app.outlines["Sidebar"]
        if !sidebar.waitForExistence(timeout: 5) || !sidebar.isHittable {
            // View › Show Sidebar.
            app.typeKey("s", modifierFlags: [.command, .control])
            _ = sidebar.waitForExistence(timeout: 5)
        }
        // A row with a badge has its title as the label and the count as the value.
        let text = sidebar.staticTexts.matching(NSPredicate(format: "value == %@ OR label == %@", title, title)).firstMatch
        guard text.waitForExistence(timeout: 5) else {
            click(find(app, title), in: app)
            return
        }
        var attempts = 0
        while !text.isHittable && attempts < 8 {
            // Rows above the visible part need an upward scroll, rows below a downward one.
            let deltaY: CGFloat = text.frame.minY < sidebar.frame.minY ? 200 : -200
            sidebar.scroll(byDeltaX: 0, deltaY: deltaY)
            attempts += 1
        }
        XCTAssertTrue(text.isHittable, "Sidebar row \(title) is not on screen")
        click(text, in: app)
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

/// A flag an expected-failure matcher can set from its closure.
private final class Flag: @unchecked Sendable {
    var isSet = false
}
