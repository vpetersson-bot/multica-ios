import XCTest

final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Keeps a screenshot in the result bundle and, when CI sets `SCREENSHOT_DIR`
    /// (via `TEST_RUNNER_SCREENSHOT_DIR`), writes it there for upload as an artifact.
    @MainActor
    private func snapshot(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !directory.isEmpty {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url)
        }
    }

    @MainActor
    func testSignedOutLaunchShowsSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Multica"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["you@company.com"].exists)
        XCTAssertTrue(app.buttons["Continue"].exists)
        snapshot(app, named: "sign-in")
    }

    @MainActor
    func testSelfHostedServerFieldIsAvailable() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()

        let disclosure = app.buttons["Self-hosted server"]
        XCTAssertTrue(disclosure.waitForExistence(timeout: 10))
        disclosure.tap()
        XCTAssertTrue(app.textFields["https://api.multica.ai"].waitForExistence(timeout: 5))
        snapshot(app, named: "sign-in-self-hosted")
    }
}
