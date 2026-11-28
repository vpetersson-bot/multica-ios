import XCTest

final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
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
