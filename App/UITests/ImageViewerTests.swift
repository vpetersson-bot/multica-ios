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
        guard let row = waitForHittable(issue, timeout: 15) else {
            return XCTFail("The demo issue never came on screen")
        }
        row.tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))

        // The comment's attachment, labelled with its file name.
        let image = app.buttons.matching(NSPredicate(format: "identifier == 'image-preview' AND label == 'detail-layout.png'"))
        var attempts = 0
        while waitForHittable(image, timeout: 1) == nil && attempts < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.35)))
            attempts += 1
        }
        guard let target = firstHittable(image) else {
            return XCTFail("The comment image never came on screen")
        }
        snapshot(app, named: "15-comment-image")
        target.tap()

        // iOS 26 can show the image with its title and toolbar hidden. The
        // Quick Look container still exists in that state (as seen in CI's tree).
        let viewer = app.otherElements["QLPreviewControllerView"]
        let opened = viewer.waitForExistence(timeout: 15)
        snapshot(app, named: "16-image-viewer")
        guard opened else { return XCTFail("Quick Look did not open") }
        XCTAssertTrue(viewer.images.firstMatch.waitForExistence(timeout: 10), "Quick Look did not display the image")

        let dismiss = viewer.buttons.matching(NSPredicate(format: "label == 'Done' OR label == 'Close'"))
        if firstHittable(dismiss) == nil {
            // A tap reveals the native controls when Quick Look hides them.
            viewer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        guard let close = waitForHittable(dismiss, timeout: 5) else {
            snapshot(app, named: "17-image-viewer-controls")
            return XCTFail("Quick Look's close button never became available")
        }
        close.tap()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 10), "Quick Look did not dismiss")
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
    }
}
