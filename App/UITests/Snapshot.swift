import UIKit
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
            try? upright(screenshot.image).pngData()?.write(to: url)
            // The accessibility tree, for debugging queries without a Mac.
            let tree = URL(fileURLWithPath: directory).appendingPathComponent("\(name).txt")
            try? app.debugDescription.write(to: tree, atomically: true, encoding: .utf8)
        }
    }

    /// Screenshots keep the device's native orientation; redraw so landscape
    /// and iPad shots are saved the way they look on screen.
    private func upright(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
