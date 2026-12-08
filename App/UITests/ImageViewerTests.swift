import XCTest

/// Tapping an image in a comment opens the native full-screen viewer (Quick Look).
final class ImageViewerTests: XCTestCase {
    /// Where the app writes main-thread backtraces when it stalls (the Debug-only
    /// `MainThreadWatchdog`). The simulator's shared folder is visible to both.
    private let stallLog: URL = {
        let shared = ProcessInfo.processInfo.environment["SIMULATOR_SHARED_RESOURCES_DIRECTORY"] ?? NSTemporaryDirectory()
        return URL(fileURLWithPath: shared).appendingPathComponent("multica-main-thread-stalls.txt")
    }()

    override func setUp() {
        continueAfterFailure = false
        // Quick Look can keep the app from idling, which makes every query slow.
        // Fail within minutes instead of running into the 15-minute default.
        executionTimeAllowance = 300
        try? FileManager.default.removeItem(at: stallLog)
    }

    /// On failure, keeps where the app's main thread was stuck, if it stalled:
    /// in the result bundle and, on CI, with the screenshots.
    override func tearDown() {
        if testRun?.hasSucceeded == false, let text = try? String(contentsOf: stallLog, encoding: .utf8), !text.isEmpty {
            let attachment = XCTAttachment(string: text)
            attachment.name = "main-thread-stalls"
            attachment.lifetime = .keepAlways
            add(attachment)
            if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !directory.isEmpty {
                let copy = URL(fileURLWithPath: directory).appendingPathComponent("main-thread-stalls.txt")
                try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
                try? text.write(to: copy, atomically: true, encoding: .utf8)
            }
        }
        super.tearDown()
    }

    /// Every loop below stops at this point, so the test can't spin forever.
    private var deadline = Date.distantFuture
    private var timeLeft: Bool { Date() < deadline }

    @MainActor
    func testTappingACommentImageOpensTheViewer() {
        deadline = Date().addingTimeInterval(180)
        let app = XCUIApplication()
        // -ui-testing turns on the main-thread watchdog; the demo data still applies.
        app.launchArguments = ["-ui-demo", "-ui-testing"]
        app.launchEnvironment["MULTICA_STALL_LOG"] = stallLog.path
        app.launch()
        XCTAssertTrue(
            (try? String(contentsOf: stallLog, encoding: .utf8))?.hasPrefix("Watching") == true,
            "The app's main-thread watchdog didn't start or can't write \(stallLog.path)")

        let issue = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Design the issue detail screen"))
        guard let row = waitForHittable(issue, timeout: 15) else {
            return XCTFail("The demo issue never came on screen")
        }
        row.tap()
        XCTAssertTrue(app.navigationBars["ACME-3"].waitForExistence(timeout: 10))

        // The comment's attachment, labelled with its file name.
        let image = app.buttons.matching(NSPredicate(format: "identifier == 'image-preview' AND label == 'detail-layout.png'"))
        guard let tapPoint = revealImage(app, matching: image) else {
            snapshot(app, named: "15-comment-image-not-visible")
            return XCTFail("The comment image never became mostly visible above the composer")
        }
        snapshot(app, named: "15-comment-image")
        tapPoint.tap()

        // iOS 26 can show the image with its title and toolbar hidden. The
        // Quick Look container still exists in that state (as seen in CI's tree),
        // but on iPad it may only expose its close button.
        let viewer = app.otherElements["QLPreviewControllerView"]
        let closeAnywhere = app.buttons.matching(
            NSPredicate(format: "identifier == 'QLOverlayDoneButtonAccessibilityIdentifier' OR label ==[c] 'close'"))
        var opened = false
        let openBy = min(Date().addingTimeInterval(15), deadline)
        repeat {
            opened = viewer.exists || closeAnywhere.firstMatch.exists
            if !opened { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        } while !opened && Date() < openBy
        snapshot(app, named: "16-image-viewer")
        guard opened else { return XCTFail("Quick Look did not open") }
        if viewer.exists {
            XCTAssertTrue(viewer.images.firstMatch.waitForExistence(timeout: 10), "Quick Look did not display the image")
        }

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
        for _ in 0..<3 where timeLeft {
            // Quick Look hides its controls after a few seconds. Don't tap the
            // image to bring them back: on iPad (10th generation) that tap
            // leaves the app's main thread busy for minutes, every query times
            // out, and the test is killed. Swipe the viewer down instead.
            if let close = firstHittable(dismiss) ?? firstHittable(closeAnywhere) {
                close.tap()
                if waitForDismissal(viewer, issueActions: issueActions, timeout: 1) {
                    dismissed = true
                    break
                }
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

    /// Scrolls until at least 60% of the image sits between the navigation bar
    /// and the pinned composer, and returns the centre of its visible part.
    /// Requiring the whole image made the loop scroll back and forth when the
    /// image was taller than the gap. At most 8 swipes, within the deadline.
    @MainActor
    private func revealImage(_ app: XCUIApplication, matching images: XCUIElementQuery) -> XCUICoordinate? {
        let composer = app.textFields["comment.composer"]
        let bar = app.navigationBars["ACME-3"]
        guard composer.waitForExistence(timeout: 5) else { return nil }
        for _ in 0..<8 where timeLeft {
            let image = waitForHittable(images, timeout: 1)
            let top = bar.frame.maxY + 4
            let bottom = composer.frame.minY - 4
            if let image {
                let frame = image.frame
                let visibleTop = max(frame.minY, top)
                let visibleBottom = min(frame.maxY, bottom)
                if visibleBottom - visibleTop >= frame.height * 0.6 {
                    let origin = app.coordinate(withNormalizedOffset: .zero)
                    return origin.withOffset(CGVector(dx: frame.midX, dy: (visibleTop + visibleBottom) / 2))
                }
            }
            // Below the gap (or not found yet): scroll content up; above it: down.
            let scrollUp = image == nil || image!.frame.midY >= (top + bottom) / 2
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: scrollUp ? 0.7 : 0.4))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: scrollUp ? 0.45 : 0.65))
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
