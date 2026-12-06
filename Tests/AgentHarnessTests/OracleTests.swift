import UnhingedCore
import XCTest

@testable import AgentHarness

/// Steps 34–35: the reference oracle and the scenario table. These need no
/// server; the live scenarios (`ScenarioRunner`) run in CI against a backend.
final class OracleTests: XCTestCase {

    // MARK: Oracle distance

    func testDistanceAgainstKnownSeparation() {
        // Zürich to Bern is about 95 km.
        let d = Oracle.distanceMetres(
            latitude1: 47.3769, longitude1: 8.5417, latitude2: 46.9480, longitude2: 7.4474)
        XCTAssertEqual(d, 95_000, accuracy: 3_000)
    }

    func testZeroDistanceForSamePoint() {
        let d = Oracle.distanceMetres(
            latitude1: 47.0, longitude1: 8.0, latitude2: 47.0, longitude2: 8.0)
        XCTAssertEqual(d, 0, accuracy: 1e-6)
    }

    // MARK: Oracle verdict

    func testDiscoverableWhenClearlyInside() {
        // 3 km apart, 50 km reach: inside even the smallest effective reach.
        XCTAssertEqual(
            Oracle.verdict(distanceMetres: 3_000, reachMetres: 50_000, cellEdgeMetres: 5_000),
            .discoverable)
    }

    func testNotDiscoverableWhenClearlyOutside() {
        // 300 km apart, 100 km reach: beyond the largest effective reach plus slack.
        XCTAssertEqual(
            Oracle.verdict(distanceMetres: 300_000, reachMetres: 100_000, cellEdgeMetres: 5_000),
            .notDiscoverable)
    }

    func testAmbiguousInTheJitterBand() {
        // Right at the reach: the ±20 % jitter and cell size make it ambiguous.
        XCTAssertEqual(
            Oracle.verdict(distanceMetres: 20_000, reachMetres: 20_000, cellEdgeMetres: 5_000),
            .ambiguous)
    }

    /// The P4 setup (35 km apart) must be decisive both ways, or the scenario
    /// would only ever SKIP.
    func testP4FixtureIsDecisive() {
        XCTAssertEqual(
            Oracle.verdict(distanceMetres: 35_000, reachMetres: 50_000, cellEdgeMetres: 5_000),
            .discoverable)
        XCTAssertEqual(
            Oracle.verdict(distanceMetres: 35_000, reachMetres: 5_000, cellEdgeMetres: 5_000),
            .notDiscoverable)
    }

    /// Raising the reach never turns a discoverable target not-discoverable
    /// (a monotonicity property the exposé names).
    func testVerdictIsMonotoneInReach() {
        let distance = 40_000.0
        var sawDiscoverable = false
        for reach in stride(from: 5_000, through: 100_000, by: 1_000) {
            let verdict = Oracle.verdict(
                distanceMetres: distance, reachMetres: reach, cellEdgeMetres: 5_000)
            if verdict == .discoverable { sawDiscoverable = true }
            // Once discoverable at some reach, a larger reach is never "not".
            if sawDiscoverable {
                XCTAssertNotEqual(verdict, .notDiscoverable, "reach \(reach)")
            }
        }
        XCTAssertTrue(sawDiscoverable)
    }

    func testVerdictFromTwoAgents() {
        let a = ScenarioRunner.cityUser("agent-a", at: ScenarioRunner.zurich)
        let b = ScenarioRunner.cityUser(
            "agent-b", at: ScenarioRunner.offset(ScenarioRunner.zurich, metresNorth: 2_000))
        XCTAssertEqual(
            Oracle.verdict(from: a, to: b, reachMetres: 50_000, cellEdgeMetres: 5_000),
            .discoverable)
    }

    // MARK: Fixtures

    func testOffsetMovesRoughlyTheRequestedDistance() {
        let moved = ScenarioRunner.offset(ScenarioRunner.zurich, metresNorth: 10_000)
        let measured = Oracle.distanceMetres(
            latitude1: ScenarioRunner.zurich.latitude, longitude1: ScenarioRunner.zurich.longitude,
            latitude2: moved.latitude, longitude2: moved.longitude)
        XCTAssertEqual(measured, 10_000, accuracy: 100)
    }

    func testCityUserOnboardsCleanly() throws {
        let user = ScenarioRunner.cityUser("agent-a", at: ScenarioRunner.zurich)
        XCTAssertNoThrow(try user.profile.validated())
        XCTAssertNoThrow(try user.home.validated())
        XCTAssertNil(
            AgeGate.refusal(
                birthDate: user.birthDate, today: CalendarDate(year: 2026, month: 12, day: 5)!))
    }

    // MARK: Scenario table

    func testEveryExposeScenarioIsPresentExactlyOnce() {
        let ids = Scenarios.all.map(\.id)
        XCTAssertEqual(Set(ids), Set(ScenarioID.allCases), "the scenario table is missing an ID")
        XCTAssertEqual(ids.count, ScenarioID.allCases.count, "a scenario ID is listed twice")
    }
}
