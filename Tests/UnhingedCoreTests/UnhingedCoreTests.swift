import XCTest

@testable import UnhingedCore

final class UnhingedCoreTests: XCTestCase {
    func testApiVersion() {
        XCTAssertEqual(UnhingedCore.apiVersion, "v1")
    }
}
