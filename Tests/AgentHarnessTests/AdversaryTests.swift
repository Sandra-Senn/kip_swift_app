import Foundation
import UnhingedCore
import XCTest

@testable import AgentHarness

/// Step 36: the pure, backend-free pieces of the adversary — the trilateration
/// solver, the boundary-probe bisection, and small helpers. The live attacks
/// (`AdversarySuite`) run in CI against a backend with PostGIS.
final class AdversaryTests: XCTestCase {

    /// Move a position by metres north/east (small-offset approximation).
    private func move(_ p: (Double, Double), north: Double, east: Double) -> (Double, Double) {
        (p.0 + north / 111_000.0, p.1 + east / (111_000.0 * cos(p.0 * .pi / 180)))
    }

    // MARK: Trilateration

    func testTrilaterationFindsTheVictimFromTightConstraints() throws {
        let victim = (47.0, 8.0)
        // Four anchors 3 km away in each direction, each within a 3.5 km reach, so
        // the feasible region is a small patch around the victim.
        let anchors = [
            move(victim, north: 3_000, east: 0),
            move(victim, north: -3_000, east: 0),
            move(victim, north: 0, east: 3_000),
            move(victim, north: 0, east: -3_000),
        ]
        let observations = anchors.map {
            Trilateration.Observation(
                latitude: $0.0, longitude: $0.1, reachMetres: 3_500, within: true)
        }
        let estimate = try XCTUnwrap(Trilateration.estimate(observations))
        let error = Oracle.distanceMetres(
            latitude1: victim.0, longitude1: victim.1,
            latitude2: estimate.latitude, longitude2: estimate.longitude)
        XCTAssertLessThan(error, 2_000, "estimate \(estimate) too far from the victim")
    }

    func testTrilaterationNilWithoutAnyWithinObservation() {
        let observations = [
            Trilateration.Observation(
                latitude: 47.0, longitude: 8.0, reachMetres: 5_000, within: false)
        ]
        XCTAssertNil(Trilateration.estimate(observations))
    }

    func testTrilaterationOutDiskRemovesFeasiblePoints() throws {
        let anchor = (47.0, 8.0)
        // In reach of a wide disk at the anchor, but out of reach of a disk
        // centred 10 km west: the western half is carved out, so the centroid is
        // pushed east of the anchor (the out-disk constraint did remove points).
        let west = move(anchor, north: 0, east: -10_000)
        let observations = [
            Trilateration.Observation(
                latitude: anchor.0, longitude: anchor.1, reachMetres: 15_000, within: true),
            Trilateration.Observation(
                latitude: west.0, longitude: west.1, reachMetres: 10_000, within: false),
        ]
        let estimate = try XCTUnwrap(Trilateration.estimate(observations))
        XCTAssertGreaterThan(
            estimate.longitude, anchor.1, "out-disk should push the centroid east of the anchor")
        let eastwardShift = Oracle.distanceMetres(
            latitude1: anchor.0, longitude1: anchor.1,
            latitude2: anchor.0, longitude2: estimate.longitude)
        XCTAssertGreaterThan(eastwardShift, 1_500)
    }

    // MARK: Boundary probe

    func testBoundaryProbeFindsTheThreshold() {
        // A synthetic monotone oracle: the victim is in reach from 7 000 m up.
        let boundary = BoundaryProbe.threshold(
            low: 5_000, high: 100_000, resolutionMetres: 100
        ) { reach in reach >= 7_000 }
        XCTAssertEqual(boundary, 7_000, accuracy: 200)
    }

    // MARK: Helpers

    func testMedian() {
        XCTAssertEqual(AdversarySuite.median([3, 1, 2]), 2)
        XCTAssertEqual(try XCTUnwrap(AdversarySuite.median([1, 2, 3, 4])), 2.5, accuracy: 1e-9)
        XCTAssertNil(AdversarySuite.median([]))
    }

    func testCellCentreOfAnInvalidIdIsNil() {
        XCTAssertNil(Adversary.cellCentre(of: RegionCellID("not-a-real-cell-id")!))
    }

    func testCellCentreOfARealCell() throws {
        // The canonical id from Cell's own documentation (UTM zone 33N), so it
        // unprojects to a real WGS84 point.
        let region = try XCTUnwrap(RegionCellID("g1:u33n:5000:4514:4054:-3:1170"))
        let centre = try XCTUnwrap(Adversary.cellCentre(of: region))
        // Somewhere on Earth; sanity bounds only (the exact value is RegionKit's).
        XCTAssertTrue((-90...90).contains(centre.latitude))
        XCTAssertTrue((-180...180).contains(centre.longitude))
    }
}
