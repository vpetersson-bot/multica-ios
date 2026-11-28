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
}
