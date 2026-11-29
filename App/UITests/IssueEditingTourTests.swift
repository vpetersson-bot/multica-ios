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
        XCTAssertTrue(find(app, "Platform").exists)
        snapshot(app, named: "11-issue-sub-issues")

        app.buttons["issue.actions"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Delete Issue"].waitForExistence(timeout: 5))
        snapshot(app, named: "12-issue-actions")
        app.buttons["Labels…"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Labels"].waitForExistence(timeout: 5))
        snapshot(app, named: "13-label-picker")
        app.navigationBars["Labels"].buttons["Done"].tap()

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
        let element = find(app, text)
        var attempts = 0
        while !element.isHittable && attempts < 6 {
            app.swipeUp()
            attempts += 1
        }
        return element
    }

    @MainActor
    private func find(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
        return firstHittable(matches) ?? matches.firstMatch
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
