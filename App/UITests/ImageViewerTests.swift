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
        guard let target = revealImage(app, matching: image) else {
            snapshot(app, named: "15-comment-image-not-visible")
            return XCTFail("The comment image never became fully visible above the composer")
        }
        snapshot(app, named: "15-comment-image")
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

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
        let issueActions = app.buttons.matching(identifier: "issue.actions")
        let canvas = viewer.otherElements["com.apple.paper.imageCanvasElementView"]
        let surface = canvas.exists ? canvas : viewer
        var dismissed = false
        for _ in 0..<3 {
            if let close = firstHittable(dismiss) {
                close.tap()
            } else if viewer.exists, viewer.isHittable {
                // A tap may reveal the overlay, but the gesture fallback does
                // not depend on the controls being exposed to accessibility.
                // The Image node can be a non-hittable Live Text subject
                // ("Liftable subject available"), so tap the canvas coordinate.
                surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                if let close = waitForHittable(dismiss, timeout: 1) { close.tap() }
            }
            if waitForDismissal(viewer, issueActions: issueActions, timeout: 1) {
                dismissed = true
                break
            }
            if viewer.exists, viewer.isHittable {
                // Start inside the rendered image, rather than swiping the
                // full-screen container's letterbox or a nested scroll view.
                let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                let end = viewer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            if waitForDismissal(viewer, issueActions: issueActions, timeout: 2) {
                dismissed = true
                break
            }
        }
        if !dismissed { snapshot(app, named: "17-image-viewer-dismiss-failed") }
        XCTAssertTrue(dismissed, "Quick Look did not dismiss")
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func revealImage(_ app: XCUIApplication, matching images: XCUIElementQuery) -> XCUIElement? {
        let composer = app.textFields["comment.composer"]
        let bar = app.navigationBars["ACME-3"]
        guard composer.waitForExistence(timeout: 5) else { return nil }
        for _ in 0..<12 {
            let image = waitForHittable(images, timeout: 1)
            let top = bar.frame.maxY + 8
            let bottom = composer.frame.minY - 24
            // A partially visible button is hittable even when its centre is
            // covered by the pinned composer. Tap only a fully exposed image.
            if let image, image.frame.minY > top, image.frame.maxY < bottom { return image }
            let scrollUp = image == nil || image!.frame.minY >= top
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: scrollUp ? 0.75 : 0.35))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: scrollUp ? 0.35 : 0.75))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        return nil
    }

    @MainActor
    private func waitForDismissal(_ viewer: XCUIElement, issueActions: XCUIElementQuery, timeout: TimeInterval) -> Bool {
        // Quick Look may retain hidden elements after dismissal. Require the
        // underlying screen to be interactive as well, so a hidden toolbar
        // or a temporarily non-hittable overlay cannot produce a false pass.
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if (!viewer.exists || !viewer.isHittable), firstHittable(issueActions) != nil { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline
        return false
    }
}
