import XCTest

@testable import RegionKit

final class RegionKitTests: XCTestCase {
    func testMinimumCellEdgeIsFiveKm() {
        XCTAssertEqual(RegionKit.minimumCellEdgeKm, 5.0)
    }
}
