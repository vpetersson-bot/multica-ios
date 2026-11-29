import XCTest

/// Tapping an image in a comment opens the native full-screen viewer (Quick Look).
final class ImageViewerTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTappingACommentImageOpensTheViewer() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-demo"]
        app.launch()

        let issue = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Design the issue detail screen"))
        XCTAssertTrue(issue.firstMatch.waitForExistence(timeout: 15))
        firstHittable(issue)?.tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))

        // The comment's attachment, labelled with its file name.
        let image = app.buttons.matching(NSPredicate(format: "identifier == 'image-preview' AND label == 'detail-layout.png'"))
        var attempts = 0
        while firstHittable(image) == nil && attempts < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.35)))
            attempts += 1
        }
        guard let target = firstHittable(image) else {
            return XCTFail("The comment image never came on screen")
        }
        snapshot(app, named: "15-comment-image")
        target.tap()

        // Quick Look titles the preview with the file name and offers Done.
        let viewer = app.navigationBars.matching(
            NSPredicate(format: "identifier CONTAINS 'detail-layout' OR label CONTAINS 'detail-layout'"))
        let done = app.buttons["Done"]
        let opened = viewer.firstMatch.waitForExistence(timeout: 15) || done.waitForExistence(timeout: 5)
        snapshot(app, named: "16-image-viewer")
        XCTAssertTrue(opened, "Quick Look did not open")
        if done.exists { done.tap() }
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
    }

    /// iPad keeps hidden, zero-size copies of some controls ahead of the visible ones.
    @MainActor
    private func firstHittable(_ query: XCUIElementQuery) -> XCUIElement? {
        query.allElementsBoundByIndex.first { $0.isHittable }
    }
}
