import XCTest

/// The editable issue detail in demo mode: sub-issues, properties, the
/// actions menu, the label picker and the Markdown editor's toolbar.
final class IssueEditingTourTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func testIssueEditingSurfaces() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()

        XCTAssertTrue(find(app, "Design the issue detail screen").waitForExistence(timeout: 15))
        find(app, "Design the issue detail screen").tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))

        XCTAssertTrue(scrollTo(app, "Markdown toolbar above the keyboard").exists)
        // The settings demo's property catalog answers first: Effort and Customer.
        XCTAssertTrue(find(app, "Effort").exists)
        snapshot(app, named: "11-issue-sub-issues")

        button(app, "issue.actions").tap()
        XCTAssertTrue(app.buttons["Delete Issue"].waitForExistence(timeout: 5))
        snapshot(app, named: "12-issue-actions")
        button(app, "Labels…").tap()
        XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 5))
        snapshot(app, named: "13-label-picker")
        app.navigationBars["Labels"].buttons["Done"].tap()
        _ = app.navigationBars["Labels"].waitForNonExistence(timeout: 5)

        let edit = app.buttons["issue.description.edit"].firstMatch
        var attempts = 0
        while !edit.isHittable && attempts < 6 {
            app.swipeDown()
            attempts += 1
        }
        if edit.waitForExistence(timeout: 5) {
            edit.tap()
            let editor = app.textViews["issue.description.editor"].firstMatch
            if editor.waitForExistence(timeout: 5) {
                editor.tap()
                XCTAssertTrue(app.buttons["Bold"].waitForExistence(timeout: 5))
                snapshot(app, named: "14-description-editor")
            }
        }
    }

    @MainActor
    private func scrollTo(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        var element = find(app, text, wait: 0)
        var attempts = 0
        while attempts < 8 && !(element.isHittable && element.frame.maxY < app.windows.firstMatch.frame.height * 0.75) {
            app.swipeUp()
            attempts += 1
            element = find(app, text, wait: 0)
        }
        return element
    }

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
}
