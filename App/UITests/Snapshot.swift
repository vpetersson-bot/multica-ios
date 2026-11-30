import XCTest

extension XCTestCase {
    /// Keeps a screenshot in the result bundle and, when CI sets `SCREENSHOT_DIR`
    /// (via `TEST_RUNNER_SCREENSHOT_DIR`), writes it there for upload as an artifact.
    @MainActor
    func snapshot(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !directory.isEmpty {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url)
            // The accessibility tree, for debugging queries without a Mac.
            let tree = URL(fileURLWithPath: directory).appendingPathComponent("\(name).txt")
            try? app.debugDescription.write(to: tree, atomically: true, encoding: .utf8)
        }
    }

    /// Polls until a match is on screen: views appear a moment after the
    /// navigation that shows them, and hidden copies exist from the start.
    @MainActor
    func waitForHittable(_ query: XCUIElementQuery, timeout: TimeInterval) -> XCUIElement? {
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
    func firstHittable(_ query: XCUIElementQuery) -> XCUIElement? {
        let count = query.count
        for index in 0..<min(count, 12) where query.element(boundBy: index).isHittable {
            return query.element(boundBy: index)
        }
        return nil
    }
}
