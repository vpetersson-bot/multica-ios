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

        // iOS 26 labels its overlay button "close". The controls may also be
        // hidden entirely, so dismissal must work without revealing a toolbar.
        let dismiss = viewer.buttons.matching(
            NSPredicate(
                format: "identifier == %@ OR label ==[c] 'Done' OR label ==[c] 'Close'",
                "QLOverlayDoneButtonAccessibilityIdentifier"))
        if let close = firstHittable(dismiss) {
            close.tap()
        } else {
            viewer.swipeDown()
        }
        let dismissed = viewer.waitForNonExistence(timeout: 10)
        if !dismissed { snapshot(app, named: "17-image-viewer-dismiss-failed") }
        XCTAssertTrue(dismissed, "Quick Look did not dismiss")
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
    }
}
