import Foundation
import XCTest

@testable import RegionKit

/// Step 25: metamorphic tests for the whole region mechanism, from the true
/// position through the sticky release to the cell-set query. Each test
/// changes the input in a way that must not change the output (or changes it
/// in a known way) and compares the two runs, so no expected value is needed.
///
/// - The result depends only on released cells, never on the true distances.
/// - The same seed and clock give the same region and the same result.
/// - Moving within the released cell changes nothing.
final class MetamorphicTests: XCTestCase {
    let key = try! GridKey(base64: Data(0..<32).base64EncodedString())
    let edge = CellEdge.minimum
    /// Thursday 2026-12-03 12:00 UTC, inside epoch 2970.
    let noon = Date(timeIntervalSince1970: 1_796_299_200)

    struct Member {
        let id: UUID
        var position: GeoPoint
    }

    // MARK: The result depends only on released cells

    /// Each organiser moves to another true position inside their released
    /// cell, which shuffles the true distances to the viewer. The releases and
    /// so the result, including its order, stay the same.
    func testShufflingTrueDistancesWithinTheReleasedCellsKeepsTheResult() throws {
        var rng = SplitMix64(seed: 250)
        let viewer = Member(id: UUID.random(using: &rng), position: try bern())
        let viewerRelease = try release(viewer, seed: 0, previous: nil)
        var organisers = try (0..<60).map { _ in
            Member(id: UUID.random(using: &rng), position: try nearBern(within: 60_000, &rng))
        }
        let releases = try organisers.enumerated().map {
            try release($0.element, seed: UInt64($0.offset + 1), previous: nil)
        }
        let before = try discover(viewer, viewerRelease, organisers, releases, reachKm: 30)
        let distancesBefore = organisers.map { distance(viewer.position, $0.position) }

        for i in organisers.indices {
            organisers[i].position = try randomPoint(in: releases[i].cell, &rng)
        }
        let again = try organisers.enumerated().map {
            try release($0.element, seed: UInt64($0.offset + 1_000), previous: releases[$0.offset])
        }
        XCTAssertEqual(again, releases)
        XCTAssertEqual(try discover(viewer, viewerRelease, organisers, again, reachKm: 30), before)

        // The change is not trivial: the true distance order did change.
        let distancesAfter = organisers.map { distance(viewer.position, $0.position) }
        XCTAssertNotEqual(ranks(distancesBefore), ranks(distancesAfter))
        XCTAssertGreaterThan(before.count, 5)
        XCTAssertLessThan(before.count, organisers.count)
    }

    /// The order in which organisers reach the query does not matter: the
    /// result is the same set in the same order.
    func testInputOrderDoesNotChangeTheResult() throws {
        var rng = SplitMix64(seed: 251)
        let viewer = Member(id: UUID.random(using: &rng), position: try bern())
        let viewerRelease = try release(viewer, seed: 0, previous: nil)
        let organisers = try (0..<40).map { _ in
            Member(id: UUID.random(using: &rng), position: try nearBern(within: 50_000, &rng))
        }
        let releases = try organisers.enumerated().map {
            try release($0.element, seed: UInt64($0.offset + 1), previous: nil)
        }
        let result = try discover(viewer, viewerRelease, organisers, releases, reachKm: 25)
        for _ in 0..<20 {
            let order = Array(organisers.indices).shuffled(using: &rng)
            XCTAssertEqual(
                try discover(
                    viewer, viewerRelease, order.map { organisers[$0] }, order.map { releases[$0] },
                    reachKm: 25),
                result)
        }
    }

    /// The position in the result says nothing about distance: over many
    /// viewers, the rank correlation between result position and the gap
    /// between the cells averages to about 0. Sorting by distance would give 1.
    func testResultOrderIsNotDistanceOrder() throws {
        var rng = SplitMix64(seed: 252)
        let organisers = try (0..<300).map { _ in
            Member(id: UUID.random(using: &rng), position: try nearBern(within: 80_000, &rng))
        }
        let releases = try organisers.enumerated().map {
            try release($0.element, seed: UInt64($0.offset + 1), previous: nil)
        }
        var correlations: [Double] = []
        for v in 0..<150 {
            let viewer = Member(
                id: UUID.random(using: &rng), position: try nearBern(within: 30_000, &rng))
            let viewerRelease = try release(viewer, seed: UInt64(10_000 + v), previous: nil)
            let result = try discover(viewer, viewerRelease, organisers, releases, reachKm: 40)
            guard result.count >= 5 else { continue }
            let cellOf = Dictionary(
                uniqueKeysWithValues: zip(organisers.map(\.id), releases.map(\.cell)))
            let gaps = try result.map { try CellSetQuery.gap(viewerRelease.cell, cellOf[$0]!) }
            correlations.append(
                spearman(ranks(Array(0..<result.count).map(Double.init)), ranks(gaps)))
        }
        XCTAssertGreaterThan(correlations.count, 100)
        let mean = correlations.reduce(0, +) / Double(correlations.count)
        XCTAssertLessThan(abs(mean), 0.1, "mean rank correlation \(mean)")
    }

    // MARK: The same seed gives the same region

    /// Two runs with the same seeds and clock give the same releases and the
    /// same result; other seeds give other releases (the seed is used).
    func testSameSeedGivesTheSameRegionAndResult() throws {
        func run(seedOffset: UInt64) throws -> (releases: [Release], result: [UUID]) {
            var rng = SplitMix64(seed: 253)
            let viewer = Member(id: UUID.random(using: &rng), position: try bern())
            let viewerRelease = try release(viewer, seed: seedOffset, previous: nil)
            let organisers = try (0..<50).map { _ in
                Member(id: UUID.random(using: &rng), position: try nearBern(within: 60_000, &rng))
            }
            let releases = try organisers.enumerated().map {
                try release($0.element, seed: seedOffset + UInt64($0.offset + 1), previous: nil)
            }
            return (
                [viewerRelease] + releases,
                try discover(viewer, viewerRelease, organisers, releases, reachKm: 30)
            )
        }
        let first = try run(seedOffset: 0)
        let second = try run(seedOffset: 0)
        XCTAssertEqual(first.releases, second.releases)
        XCTAssertEqual(first.result, second.result)

        let other = try run(seedOffset: 7_777)
        let changed = zip(first.releases, other.releases).filter { $0.0 != $0.1 }.count
        // With r₉₀ = c/2 two independent draws often land in the same cell
        // (19 of 51 differ here), so only ask that the seed matters at all.
        XCTAssertGreaterThan(changed, first.releases.count / 5)
    }

    // MARK: Moving within the released cell changes nothing

    /// The viewer walks around inside their released cell: every request
    /// returns the same release and the same result.
    func testViewerMovingWithinTheReleasedCellKeepsTheResult() throws {
        var rng = SplitMix64(seed: 254)
        var viewer = Member(id: UUID.random(using: &rng), position: try bern())
        let first = try release(viewer, seed: 0, previous: nil)
        let organisers = try (0..<40).map { _ in
            Member(id: UUID.random(using: &rng), position: try nearBern(within: 50_000, &rng))
        }
        let releases = try organisers.enumerated().map {
            try release($0.element, seed: UInt64($0.offset + 1), previous: nil)
        }
        let result = try discover(viewer, first, organisers, releases, reachKm: 20)
        var current = first
        for step in 0..<200 {
            viewer.position = try randomPoint(in: first.cell, &rng)
            current = try release(viewer, seed: UInt64(5_000 + step), previous: current)
            XCTAssertEqual(current, first)
            XCTAssertEqual(try discover(viewer, current, organisers, releases, reachKm: 20), result)
        }
    }

    /// Same for organisers, across positions worldwide and several cell edges.
    func testOrganiserMovingWithinTheReleasedCellKeepsTheRelease() throws {
        var rng = SplitMix64(seed: 255)
        let edges = try [5_000, 10_000, 25_000].map { try CellEdge(metres: $0) }
        for i in 0..<300 {
            var organiser = Member(
                id: UUID.random(using: &rng), position: try anywhere(&rng))
            let edge = edges[i % edges.count]
            let first = try release(organiser, seed: UInt64(i), edge: edge, previous: nil)
            for move in 0..<10 {
                organiser.position = try randomPoint(in: first.cell, &rng)
                XCTAssertEqual(
                    try release(
                        organiser, seed: UInt64(100_000 + 10 * i + move), edge: edge,
                        previous: first),
                    first)
            }
        }
    }

    // MARK: Pipeline

    /// The released cell of `member`, with a fixed clock and seeded noise.
    func release(_ member: Member, seed: UInt64, edge: CellEdge? = nil, previous: Release?) throws
        -> Release
    {
        try StickyRelease(key: key, controlPlane: FixedControlPlane(date: noon, seed: seed))
            .release(member.position, user: member.id, edge: edge ?? self.edge, previous: previous)
    }

    /// What `viewer` sees: the organisers whose released cells are in the
    /// set, in result order. Only cells go in; true positions are not passed.
    func discover(
        _ viewer: Member, _ viewerRelease: Release, _ organisers: [Member], _ releases: [Release],
        reachKm: Int
    ) throws -> [UUID] {
        let query = try CellSetQuery(
            key: key, viewer: viewer.id, cell: viewerRelease.cell,
            reach: Reach(metres: reachKm * 1_000), epoch: viewerRelease.epoch)
        let found = try zip(organisers, releases).filter {
            try query.includes($0.1.cell, organiser: $0.0.id)
        }
        return query.ordered(found.map(\.0.id), id: { $0 })
    }

    // MARK: Helpers

    private func bern() throws -> GeoPoint { try GeoPoint(latitude: 46.948, longitude: 7.4474) }

    /// A position up to `radius` metres east and north of Bern, in LV95.
    private func nearBern(within radius: Double, _ rng: inout SplitMix64) throws -> GeoPoint {
        let centre = try Projector.project(bern())
        return try Projector.unproject(
            PlanarPoint(
                easting: centre.easting + Double.random(in: -radius...radius, using: &rng),
                northing: centre.northing + Double.random(in: -radius...radius, using: &rng),
                projection: centre.projection))
    }

    private func anywhere(_ rng: inout SplitMix64) throws -> GeoPoint {
        try GeoPoint(
            latitude: Double.random(in: -79...83, using: &rng),
            longitude: Double.random(in: -180..<180, using: &rng))
    }

    /// A uniform random position inside `cell`, borders excluded.
    private func randomPoint(in cell: Cell, _ rng: inout SplitMix64) throws -> GeoPoint {
        let size = Double(cell.edge.metres)
        return try Projector.unproject(
            PlanarPoint(
                easting: cell.minEasting + Double.random(in: 0.001..<(size - 0.001), using: &rng),
                northing: cell.minNorthing + Double.random(in: 0.001..<(size - 0.001), using: &rng),
                projection: cell.projection))
    }

    private func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        CellSetQuery.sphericalDistance(a, b)
    }

    /// Ranks 0, 1, … of `values`; tied values share their average rank, so
    /// ties (many gaps are 0) add no correlation of their own.
    private func ranks(_ values: [Double]) -> [Double] {
        let sorted = values.indices.sorted { values[$0] < values[$1] }
        var result = [Double](repeating: 0, count: values.count)
        var start = 0
        while start < sorted.count {
            var end = start
            while end + 1 < sorted.count, values[sorted[end + 1]] == values[sorted[start]] {
                end += 1
            }
            for i in start...end { result[sorted[i]] = Double(start + end) / 2 }
            start = end + 1
        }
        return result
    }

    /// Pearson correlation of two rank vectors: Spearman's ρ.
    private func spearman(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(a.count)
        let ma = a.reduce(0, +) / n, mb = b.reduce(0, +) / n
        var cov = 0.0, va = 0.0, vb = 0.0
        for (x, y) in zip(a, b) {
            cov += (x - ma) * (y - mb)
            va += (x - ma) * (x - ma)
            vb += (y - mb) * (y - mb)
        }
        return va > 0 && vb > 0 ? cov / (va * vb).squareRoot() : 0
    }
}
