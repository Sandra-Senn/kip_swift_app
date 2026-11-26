import XCTest

/// Smoke test: the app launches and shows its title.
final class LaunchTests: XCTestCase {
    @MainActor
    func testAppLaunchesAndShowsTitle() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["title"].waitForExistence(timeout: 10))
    }
}
