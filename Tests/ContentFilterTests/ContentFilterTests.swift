import XCTest

@testable import ContentFilter

final class ContentFilterTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertNotNil(ContentFilter.self)
    }
}
