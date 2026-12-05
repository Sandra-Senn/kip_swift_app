import Foundation
import XCTest

@testable import RegionKit

/// Step 22: the reach slider as a cell-set query (exposé Appendix G, steps 5
/// and 6). Seeded, so every run checks the same cases.
final class CellSetQueryTests: XCTestCase {
    let key = try! GridKey(base64: Data(0..<32).base64EncodedString())
    let edge = CellEdge.minimum
    let viewer = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    let epoch = 2_900

    /// Bern, in LV95, on the unshifted grid.
    func bernCell(edge: CellEdge = .minimum) throws -> Cell {
        try Grid.cell(
            containing: Projector.project(GeoPoint(latitude: 46.948, longitude: 7.4474)),
            edge: edge, origin: .zero)
    }

    func query(_ cell: Cell, reachKm: Int, epoch: Int? = nil) throws -> CellSetQuery {
        try CellSetQuery(
            key: key, viewer: viewer, cell: cell, reach: Reach(metres: reachKm * 1_000),
            epoch: epoch ?? self.epoch)
    }

    /// The cell `columns` cells east of `cell`, in the same grid.
    func shifted(_ cell: Cell, columns: Int) -> Cell {
        Cell(
            projection: cell.projection, edge: cell.edge, origin: cell.origin,
            column: cell.column + columns, row: cell.row)
    }

    // MARK: Reach

    /// R ∈ [c_min, 100 km]: a reach below the cloak would be a finer filter,
    /// hence an oracle (Dhondt et al., 2024).
    func testReachMustLieBetweenMinimumCellEdgeAnd100Km() {
        XCTAssertThrowsError(try Reach(metres: 4_999)) {
            XCTAssertEqual($0 as? CellSetQueryError, .reachOutOfRange)
        }
        XCTAssertThrowsError(try Reach(metres: 100_001)) {
            XCTAssertEqual($0 as? CellSetQueryError, .reachOutOfRange)
        }
        XCTAssertNoThrow(try Reach(metres: 5_000))
        XCTAssertNoThrow(try Reach(metres: 100_000))
    }

    /// A viewer who chose a coarser cell cannot filter finer than it.
    func testReachMustNotBeBelowTheViewersCellEdge() throws {
        let coarse = try bernCell(edge: CellEdge(metres: 20_000))
        XCTAssertThrowsError(try query(coarse, reachKm: 10)) {
            XCTAssertEqual($0 as? CellSetQueryError, .reachBelowCellEdge)
        }
        XCTAssertNoThrow(try query(coarse, reachKm: 20))
    }

    // MARK: Jitter η

    func testJitterLiesWithinDeltaAndIsStablePerPairAndEpoch() {
        var rng = SplitMix64(seed: 22)
        var values: [Double] = []
        for _ in 0..<2_000 {
            let target = UUID.random(using: &rng)
            let eta = CellSetQuery.jitter(key: key, viewer: viewer, target: target, epoch: epoch)
            XCTAssertLessThanOrEqual(abs(eta), CellSetQuery.jitterBound)
            XCTAssertEqual(
                eta, CellSetQuery.jitter(key: key, viewer: viewer, target: target, epoch: epoch))
            values.append(eta)
        }
        // Roughly uniform on [−δ, δ]: mean near 0, both ends reached.
        let mean = values.reduce(0, +) / Double(values.count)
        XCTAssertLessThan(abs(mean), 0.01)
        XCTAssertLessThan(values.min()!, -0.19)
        XCTAssertGreaterThan(values.max()!, 0.19)
    }

    func testJitterChangesWithEpochTargetViewerAndKey() throws {
        let target = UUID(uuidString: "00000000-0000-0000-0000-0000000000B0")!
        let base = CellSetQuery.jitter(key: key, viewer: viewer, target: target, epoch: epoch)
        let otherKey = try GridKey(base64: Data(repeating: 1, count: 32).base64EncodedString())
        XCTAssertNotEqual(
            base, CellSetQuery.jitter(key: key, viewer: viewer, target: target, epoch: epoch + 1))
        XCTAssertNotEqual(
            base, CellSetQuery.jitter(key: key, viewer: target, target: viewer, epoch: epoch))
        XCTAssertNotEqual(
            base, CellSetQuery.jitter(key: otherKey, viewer: viewer, target: target, epoch: epoch))
    }

    // MARK: Which cells are in the set

    func testOwnCellAndNeighboursAreAlwaysIncluded() throws {
        let cell = try bernCell()
        let query = try query(cell, reachKm: 5)
        var rng = SplitMix64(seed: 1)
        for target in [cell] + cell.neighbours {
            for _ in 0..<50 {
                XCTAssertTrue(try query.includes(target, organiser: UUID.random(using: &rng)))
            }
        }
    }

    /// Same grid, target k cells east: the gap is (k − 1)·c, and the target is
    /// in the set exactly when the gap is at most R·(1 + η) for that pair.
    func testTargetIsIncludedExactlyWithinTheJitteredReach() throws {
        let cell = try bernCell()
        let query = try query(cell, reachKm: 20)
        var rng = SplitMix64(seed: 2)
        var included = 0, excluded = 0
        for _ in 0..<300 {
            let organiser = UUID.random(using: &rng)
            let eta = CellSetQuery.jitter(key: key, viewer: viewer, target: organiser, epoch: epoch)
            for k in 2...7 {
                let gap = Double((k - 1) * edge.metres)
                // Skip gaps within a metre of the threshold (projection rounding).
                guard abs(gap - 20_000 * (1 + eta)) > 1 else { continue }
                let expected = gap <= 20_000 * (1 + eta)
                let actual = try query.includes(shifted(cell, columns: k), organiser: organiser)
                XCTAssertEqual(actual, expected, "k = \(k), η = \(eta)")
                if actual { included += 1 } else { excluded += 1 }
            }
        }
        XCTAssertGreaterThan(included, 0)
        XCTAssertGreaterThan(excluded, 0)
    }

    /// Gaps below R·(1 − δ) are always in, gaps above R·(1 + δ) never.
    func testJitterOnlyBlursTheBorder() throws {
        let cell = try bernCell()
        let query = try query(cell, reachKm: 50)
        var rng = SplitMix64(seed: 3)
        for _ in 0..<200 {
            let organiser = UUID.random(using: &rng)
            // Gaps 35 km (< 40 km) and 65 km (> 60 km).
            XCTAssertTrue(try query.includes(shifted(cell, columns: 8), organiser: organiser))
            XCTAssertFalse(try query.includes(shifted(cell, columns: 14), organiser: organiser))
        }
    }

    /// A larger reach never removes a target (same pair, same epoch).
    func testLargerReachNeverRemovesATarget() throws {
        let cell = try bernCell()
        var rng = SplitMix64(seed: 4)
        for _ in 0..<100 {
            let organiser = UUID.random(using: &rng)
            let target = shifted(cell, columns: Int.random(in: 1...25, using: &rng))
            var wasIncluded = false
            for km in stride(from: 5, through: 100, by: 5) {
                let isIncluded = try query(cell, reachKm: km).includes(target, organiser: organiser)
                XCTAssertFalse(wasIncluded && !isIncluded, "\(km) km")
                wasIncluded = isIncluded
            }
        }
    }

    /// Exposé P2: B about 1 km from A but in another user's grid still finds
    /// A's activity at the smallest reach, whatever both grids look like.
    func testNearbyCellOfAnotherGridIsFoundAtTheSmallestReach() throws {
        var rng = SplitMix64(seed: 5)
        let a = try GeoPoint(latitude: 46.948, longitude: 7.4474)
        let b = try GeoPoint(latitude: 46.948, longitude: 7.4605)  // ≈ 1 km east
        for _ in 0..<200 {
            let organiser = UUID.random(using: &rng)
            let viewerCell = try Grid.cell(
                containing: b, edge: edge, key: key, user: viewer, epoch: epoch)
            let targetCell = try Grid.cell(
                containing: a, edge: edge, key: key, user: organiser, epoch: epoch)
            XCTAssertTrue(
                try query(viewerCell, reachKm: 5).includes(targetCell, organiser: organiser))
        }
    }

    /// Exposé N2: B about 300 km away is not found, even at R_max.
    func testFarAwayCellIsNotFound() throws {
        let viewerCell = try bernCell()
        let paris = try Grid.cell(
            containing: Projector.project(GeoPoint(latitude: 48.8566, longitude: 2.3522)),
            edge: edge, origin: .zero)
        XCTAssertFalse(try query(viewerCell, reachKm: 100).includes(paris, organiser: UUID()))
    }

    /// LV95 near the border and UTM 32N on the other side are compared by
    /// position, not by index.
    func testCellsInDifferentProjectionsAreCompared() throws {
        let chiasso = try GeoPoint(latitude: 45.835, longitude: 9.031)
        let como = try GeoPoint(latitude: 45.808, longitude: 9.085)  // Italy, ≈ 5 km
        let viewerCell = try Grid.cell(
            containing: Projector.project(chiasso), edge: edge, origin: .zero)
        let targetCell = try Grid.cell(
            containing: Projector.project(como), edge: edge, origin: .zero)
        XCTAssertEqual(viewerCell.projection, .lv95)
        XCTAssertEqual(targetCell.projection, .utm(zone: 32, hemisphere: .north))
        XCTAssertTrue(try query(viewerCell, reachKm: 10).includes(targetCell, organiser: UUID()))
    }

    func testCellsAcrossTheAntimeridianAreCompared() throws {
        let east = try GeoPoint(latitude: -16.5, longitude: 179.98)
        let west = try GeoPoint(latitude: -16.5, longitude: -179.98)
        let viewerCell = try Grid.cell(
            containing: Projector.project(east), edge: edge, origin: .zero)
        let targetCell = try Grid.cell(
            containing: Projector.project(west), edge: edge, origin: .zero)
        XCTAssertNotEqual(viewerCell.projection, targetCell.projection)
        XCTAssertTrue(try query(viewerCell, reachKm: 10).includes(targetCell, organiser: UUID()))
    }

    // MARK: Candidates from the geohash index

    /// Every cell in the set has an index geohash that starts with one of the
    /// candidates, so the database lookup misses nothing, for every cell edge
    /// of the target up to the largest.
    func testCandidatesContainEveryIncludedCell() throws {
        var rng = SplitMix64(seed: 6)
        let viewerCell = try bernCell()
        let query = try query(viewerCell, reachKm: 100)
        let candidates = try query.candidateGeohashes()
        var checked = 0
        for _ in 0..<500 {
            let edgeKm = [5, 10, 20, 50, 100].randomElement(using: &rng)!
            let point = try GeoPoint(
                latitude: 46.948 + Double.random(in: -2...2, using: &rng),
                longitude: 7.4474 + Double.random(in: -3...3, using: &rng))
            let target = try Grid.cell(
                containing: point, edge: CellEdge(metres: edgeKm * 1_000), key: key,
                user: UUID.random(using: &rng), epoch: epoch)
            guard try query.includes(target, organiser: UUID.random(using: &rng)) else {
                continue
            }
            checked += 1
            let index = try Geohash.index(of: target, precision: CellSetQuery.indexPrecision)
            XCTAssertTrue(
                candidates.contains { index.rawValue.hasPrefix($0.rawValue) }, target.id)
        }
        XCTAssertGreaterThan(checked, 50)
    }

    func testCandidatesWorkNearTheEdgeOfUTM() throws {
        let north = try Grid.cell(
            containing: Projector.project(GeoPoint(latitude: 83.9, longitude: 10)),
            edge: CellEdge(metres: 100_000), origin: .zero)
        let candidates = try query(north, reachKm: 100).candidateGeohashes()
        XCTAssertFalse(candidates.isEmpty)
        XCTAssertTrue(candidates.allSatisfy { $0.precision <= CellSetQuery.indexPrecision })
    }

    // MARK: Order

    /// Stable per viewer and epoch, a permutation of the input, and different
    /// for another viewer or epoch, so the order says nothing about distance.
    func testOrderIsStablePseudoRandom() throws {
        var rng = SplitMix64(seed: 7)
        let items = (0..<30).map { _ in UUID.random(using: &rng) }
        let query = try query(bernCell(), reachKm: 20)
        let ordered = query.ordered(items, id: { $0 })
        XCTAssertEqual(Set(ordered), Set(items))
        XCTAssertEqual(ordered.count, items.count)
        XCTAssertEqual(query.ordered(items.shuffled(using: &rng), id: { $0 }), ordered)
        XCTAssertNotEqual(ordered, items)

        let nextEpoch = try self.query(bernCell(), reachKm: 20, epoch: epoch + 1)
        XCTAssertNotEqual(nextEpoch.ordered(items, id: { $0 }), ordered)
        let otherViewer = try CellSetQuery(
            key: key, viewer: UUID(), cell: bernCell(), reach: Reach(metres: 20_000),
            epoch: epoch)
        XCTAssertNotEqual(otherViewer.ordered(items, id: { $0 }), ordered)
    }
}
