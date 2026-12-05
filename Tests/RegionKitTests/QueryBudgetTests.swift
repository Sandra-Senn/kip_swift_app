import Foundation
import XCTest

@testable import RegionKit

/// Step 23: query budget and implausible position jumps (exposé Appendix G
/// step 6, attack A4: "budget exhausted → 429").
final class QueryBudgetTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let alex = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    let sam = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

    // MARK: Budget

    func testThirtyQueriesPerHourThenExhausted() async {
        let budget = QueryBudget<UUID>()
        for index in 0..<30 {
            let decision = await budget.spend(alex, at: start.addingTimeInterval(Double(index)))
            XCTAssertEqual(decision, .allowed(remaining: 29 - index))
        }
        let refused = await budget.spend(alex, at: start.addingTimeInterval(60))
        // The oldest query (at `start`) leaves the window one hour later.
        XCTAssertEqual(refused, .exhausted(retryAfter: 3_600 - 60))
    }

    /// A refused query does not count, so retrying does not push the window.
    func testRefusedQueriesDoNotCount() async {
        let budget = QueryBudget<UUID>(limit: 2, window: 100)
        _ = await budget.spend(alex, at: start)
        _ = await budget.spend(alex, at: start.addingTimeInterval(10))
        for second in 20..<90 {
            let decision = await budget.spend(alex, at: start.addingTimeInterval(Double(second)))
            XCTAssertEqual(decision, .exhausted(retryAfter: 100 - Double(second)))
        }
        let again = await budget.spend(alex, at: start.addingTimeInterval(100))
        XCTAssertEqual(again, .allowed(remaining: 0))
    }

    /// A sliding window: no burst of 2 × limit around a window border.
    func testWindowSlidesInsteadOfResettingEachHour() async {
        let budget = QueryBudget<UUID>(limit: 3, window: 3_600)
        for second in [3_500.0, 3_550, 3_590] {
            _ = await budget.spend(alex, at: start.addingTimeInterval(second))
        }
        let justAfter = await budget.spend(alex, at: start.addingTimeInterval(3_610))
        XCTAssertEqual(justAfter, .exhausted(retryAfter: 3_500 + 3_600 - 3_610))
    }

    func testAccountsHaveTheirOwnBudget() async {
        let budget = QueryBudget<UUID>(limit: 1, window: 3_600)
        let first = await budget.spend(alex, at: start)
        let second = await budget.spend(sam, at: start)
        XCTAssertEqual(first, .allowed(remaining: 0))
        XCTAssertEqual(second, .allowed(remaining: 0))
        let third = await budget.spend(alex, at: start)
        XCTAssertEqual(third, .exhausted(retryAfter: 3_600))
    }

    /// Keys whose queries all left the window are dropped, so memory stays
    /// bounded by the accounts active in the last hour.
    func testIdleKeysAreForgotten() async {
        let budget = QueryBudget<UUID>(limit: 5, window: 3_600)
        var rng = SplitMix64(seed: 23)
        for _ in 0..<1_000 {
            _ = await budget.spend(UUID.random(using: &rng), at: start)
        }
        let trackedBefore = await budget.trackedKeys
        XCTAssertEqual(trackedBefore, 1_000)
        _ = await budget.spend(alex, at: start.addingTimeInterval(3_601))
        let trackedAfter = await budget.trackedKeys
        XCTAssertEqual(trackedAfter, 1)
    }

    func testClockGoingBackwardsDoesNotGrantExtraQueries() async {
        let budget = QueryBudget<UUID>(limit: 2, window: 3_600)
        _ = await budget.spend(alex, at: start)
        _ = await budget.spend(alex, at: start)
        let earlier = await budget.spend(alex, at: start.addingTimeInterval(-7_200))
        XCTAssertEqual(earlier, .exhausted(retryAfter: 3_600))
    }

    // MARK: Position jumps

    let bern = try! GeoPoint(latitude: 46.948, longitude: 7.4474)
    let zurich = try! GeoPoint(latitude: 47.3769, longitude: 8.5417)  // ≈ 95 km
    let newYork = try! GeoPoint(latitude: 40.7128, longitude: -74.006)  // ≈ 6300 km

    func bernCell(edgeKm: Int = 5) throws -> Cell {
        try Grid.cell(
            containing: Projector.project(bern), edge: CellEdge(metres: edgeKm * 1_000),
            origin: .zero)
    }

    func testTrainAndFlightSpeedsArePlausible() throws {
        let previous = PositionReport(cell: try bernCell(), at: start)
        // Bern–Zurich in an hour, Bern–New York in nine hours.
        XCTAssertTrue(
            PositionPlausibility.isPlausible(
                zurich, at: start.addingTimeInterval(3_600), after: previous))
        XCTAssertTrue(
            PositionPlausibility.isPlausible(
                newYork, at: start.addingTimeInterval(9 * 3_600), after: previous))
    }

    func testTeleportIsImplausible() throws {
        let previous = PositionReport(cell: try bernCell(), at: start)
        XCTAssertFalse(
            PositionPlausibility.isPlausible(
                zurich, at: start.addingTimeInterval(60), after: previous))
        XCTAssertFalse(
            PositionPlausibility.isPlausible(
                newYork, at: start.addingTimeInterval(3_600), after: previous))
    }

    /// The previous position is not stored, only its cell, and the noise
    /// puts the true position up to about 1.2 c from the centre. Anywhere
    /// within the movement threshold of the cell is therefore never a jump,
    /// even right away.
    func testMovingNearThePreviousCellIsNeverAJump() throws {
        var rng = SplitMix64(seed: 5)
        for edgeKm in [5, 20, 100] {
            let cell = try bernCell(edgeKm: edgeKm)
            let previous = PositionReport(cell: cell, at: start)
            let centre = try cell.centre()
            for _ in 0..<200 {
                // Up to 1.9 c from the centre, in any direction.
                let reach = Double(edgeKm) * 1.9 / 111.0
                let point = try GeoPoint(
                    latitude: centre.latitude + Double.random(in: -reach...reach, using: &rng)
                        / 2.squareRoot(),
                    longitude: centre.longitude + Double.random(in: -reach...reach, using: &rng)
                        / 2.squareRoot() / cos(centre.latitude * .pi / 180))
                XCTAssertTrue(PositionPlausibility.isPlausible(point, at: start, after: previous))
            }
        }
    }

    func testReportBeforeThePreviousOneCountsAsNoTimePassed() throws {
        let previous = PositionReport(cell: try bernCell(), at: start)
        XCTAssertFalse(
            PositionPlausibility.isPlausible(
                zurich, at: start.addingTimeInterval(-3_600), after: previous))
    }
}
