import Foundation
import XCTest

@testable import RegionKit

/// Step 21: sticky release. Noise, then snap to the user's grid, and keep only
/// the cell; a new draw only after moving away or in a new epoch (exposé
/// Appendix G, step 4).
final class StickyReleaseTests: XCTestCase {
    let key = try! GridKey(base64: Data(0..<32).base64EncodedString())
    let fiveKm = CellEdge.minimum
    /// Thursday 2026-12-03 12:00 UTC, inside epoch 2970.
    let noon = Date(timeIntervalSince1970: 1_796_299_200)

    func releaser(seed: UInt64, at date: Date? = nil) -> StickyRelease {
        StickyRelease(key: key, controlPlane: FixedControlPlane(date: date ?? noon, seed: seed))
    }

    // MARK: Epoch

    func testEpochIsSevenDaysFromTheUnixEpoch() {
        XCTAssertEqual(Epoch.index(of: Date(timeIntervalSince1970: 0)), 0)
        XCTAssertEqual(Epoch.index(of: Date(timeIntervalSince1970: 604_799.999)), 0)
        XCTAssertEqual(Epoch.index(of: Date(timeIntervalSince1970: 604_800)), 1)
        XCTAssertEqual(Epoch.index(of: Date(timeIntervalSince1970: -1)), -1)
        XCTAssertEqual(Epoch.index(of: noon), 2970)
    }

    // MARK: Sticky

    /// Exposé A3: repeated requests from the same place give one cell, so the
    /// noise cannot be averaged out. A stationary user redraws with
    /// probability < 0.1 % (threshold 2c from the cell centre).
    func testStationaryUserKeepsOneCell() throws {
        var rng = SplitMix64(seed: 21)
        var redraws = 0
        let users = 2_000
        for i in 0..<users {
            let position = try randomPosition(using: &rng)
            let user = UUID.random(using: &rng)
            let first = try releaser(seed: UInt64(i)).release(
                position, user: user, edge: fiveKm, previous: nil)
            // A later request draws different noise if it draws at all.
            let again = try releaser(seed: UInt64(i) + 1_000_000).release(
                position, user: user, edge: fiveKm, previous: first)
            if again != first { redraws += 1 }
        }
        XCTAssertLessThanOrEqual(redraws, 6, "\(redraws) of \(users) stationary users redrew")
    }

    func testRepeatedRequestsReturnTheSameRelease() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let user = UUID()
        var release = try releaser(seed: 1).release(zurich, user: user, edge: fiveKm, previous: nil)
        let first = release
        for seed in 2..<1_002 {
            release = try releaser(seed: UInt64(seed)).release(
                zurich, user: user, edge: fiveKm, previous: release)
        }
        XCTAssertEqual(release, first)
    }

    func testMovingFarGivesANewDraw() throws {
        var rng = SplitMix64(seed: 22)
        for i in 0..<200 {
            let position = try randomPosition(using: &rng)
            let user = UUID.random(using: &rng)
            let first = try releaser(seed: UInt64(i)).release(
                position, user: user, edge: fiveKm, previous: nil)
            // 50 km (10 c) north in the cell's projection.
            let here = try Projector.project(position, using: first.cell.projection)
            let moved = try Projector.unproject(
                PlanarPoint(
                    easting: here.easting, northing: here.northing + 50_000,
                    projection: here.projection))
            let second = try releaser(seed: UInt64(i)).release(
                moved, user: user, edge: fiveKm, previous: first)
            XCTAssertNotEqual(second.cell, first.cell)
            XCTAssertEqual(second.epoch, first.epoch)
        }
    }

    func testNewEpochRedrawsOnANewGrid() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let user = UUID()
        let first = try releaser(seed: 1).release(zurich, user: user, edge: fiveKm, previous: nil)
        let nextWeek = noon.addingTimeInterval(Epoch.length)
        let second = try releaser(seed: 1, at: nextWeek).release(
            zurich, user: user, edge: fiveKm, previous: first)
        XCTAssertEqual(second.epoch, first.epoch + 1)
        XCTAssertEqual(
            second.cell.origin,
            GridOrigin.derive(key: key, user: user, epoch: second.epoch, edge: fiveKm))
        XCTAssertNotEqual(second.cell.origin, first.cell.origin)
    }

    /// Users may only raise c; a new edge is a new draw on a grid of that edge.
    func testChangingTheCellEdgeRedraws() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let user = UUID()
        let first = try releaser(seed: 1).release(zurich, user: user, edge: fiveKm, previous: nil)
        let tenKm = try CellEdge(metres: 10_000)
        let second = try releaser(seed: 1).release(zurich, user: user, edge: tenKm, previous: first)
        XCTAssertEqual(second.cell.edge, tenKm)
    }

    // MARK: What is released

    /// The released cell is close to the true position, but noisy: with
    /// r₉₀ = c/2, at least 90 % of cell centres lie within c/2 + c·√2/2.
    func testReleasedCellIsNearTheTruePosition() throws {
        var rng = SplitMix64(seed: 23)
        var near = 0
        let n = 2_000
        for i in 0..<n {
            let position = try randomPosition(using: &rng)
            let release = try releaser(seed: UInt64(i)).release(
                position, user: UUID.random(using: &rng), edge: fiveKm, previous: nil)
            let here = try Projector.project(position, using: release.cell.projection)
            let half = Double(fiveKm.metres) / 2
            let dx = here.easting - (release.cell.minEasting + half)
            let dy = here.northing - (release.cell.minNorthing + half)
            if (dx * dx + dy * dy).squareRoot() <= half + half * 2.0.squareRoot() { near += 1 }
        }
        XCTAssertGreaterThanOrEqual(Double(near) / Double(n), 0.9)
    }

    /// The same seed and clock give the same release (test harness, step 25).
    func testSameSeedGivesTheSameRelease() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let user = UUID()
        XCTAssertEqual(
            try releaser(seed: 9).release(zurich, user: user, edge: fiveKm, previous: nil),
            try releaser(seed: 9).release(zurich, user: user, edge: fiveKm, previous: nil))
    }

    /// Rule 4: a release holds no coordinate, only integers of the cell.
    func testReleaseHoldsNoCoordinate() throws {
        let release = try releaser(seed: 1).release(
            GeoPoint(latitude: 47.3769, longitude: 8.5417), user: UUID(), edge: fiveKm,
            previous: nil)
        var values: [Any] = [release]
        while let value = values.popLast() {
            XCTAssertFalse(value is Double || value is Float, "stored value \(value)")
            values.append(contentsOf: Mirror(reflecting: value).children.map(\.value))
        }
    }

    /// Without a test control plane: real clock and the system's secure generator.
    func testProductionPathUsesTheClockAndFreshNoise() throws {
        let releaser = StickyRelease(key: key)
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let user = UUID()
        let before = Epoch.index(of: Date())
        let releases = try (0..<50).map { _ in
            try releaser.release(zurich, user: user, edge: fiveKm, previous: nil)
        }
        let after = Epoch.index(of: Date())
        XCTAssertTrue(releases.allSatisfy { (before...after).contains($0.epoch) })
        XCTAssertGreaterThan(Set(releases.map(\.cell)).count, 1)
    }

    func testPolarPositionIsRejected() {
        XCTAssertThrowsError(
            try releaser(seed: 1).release(
                GeoPoint(latitude: 85, longitude: 0), user: UUID(), edge: fiveKm, previous: nil)
        ) { error in
            XCTAssertEqual(error as? ProjectionError, .outsideSupportedArea)
        }
    }

    // MARK: Helpers

    private func randomPosition(using rng: inout SplitMix64) throws -> GeoPoint {
        if Bool.random(using: &rng) {  // Switzerland: LV95
            return try GeoPoint(
                latitude: Double.random(in: 46...47.6, using: &rng),
                longitude: Double.random(in: 6.2...10.2, using: &rng))
        }
        return try GeoPoint(
            latitude: Double.random(in: -79...83, using: &rng),
            longitude: Double.random(in: -180..<180, using: &rng))
    }
}

/// Fixed clock and seed for the tests.
struct FixedControlPlane: TestControlPlane {
    let date: Date
    let seed: UInt64
    func now() -> Date { date }
    func makeGenerator() -> any RandomNumberGenerator { SplitMix64(seed: seed) }
}
