import Foundation
import XCTest

@testable import RegionKit

/// Step 18: km grid with a per-user, per-epoch origin offset (exposé Appendix G, step 3).
final class GridTests: XCTestCase {
    let key = try! GridKey(base64: Data(0..<32).base64EncodedString())
    let user = UUID(uuidString: "3F2B8C1E-7D4A-4E9B-9C2F-1A2B3C4D5E6F")!
    let fiveKm = try! CellEdge(metres: 5_000)

    // MARK: Cell edge and key

    func testCellEdgeHasFloorAndCeiling() throws {
        XCTAssertEqual(CellEdge.minimum.metres, Int(RegionKit.minimumCellEdgeKm * 1_000))
        XCTAssertEqual(try CellEdge(metres: 5_000).metres, 5_000)
        XCTAssertEqual(try CellEdge(metres: 100_000).metres, 100_000)
        for metres in [-5_000, 0, 4_999, 100_001] {
            XCTAssertThrowsError(try CellEdge(metres: metres)) { error in
                XCTAssertEqual(error as? GridError, .invalidCellEdge)
            }
        }
    }

    func testKeyNeedsAtLeast32Bytes() throws {
        XCTAssertThrowsError(try GridKey(base64: Data(count: 31).base64EncodedString())) { error in
            XCTAssertEqual(error as? GridError, .invalidKey)
        }
        XCTAssertNoThrow(try GridKey(base64: Data(count: 32).base64EncodedString()))
        XCTAssertThrowsError(try GridKey(base64: "not base64!")) { error in
            XCTAssertEqual(error as? GridError, .invalidKey)
        }
    }

    func testKeyDescriptionIsRedacted() {
        XCTAssertEqual("\(key)", "GridKey(redacted)")
        XCTAssertEqual(String(reflecting: key), "GridKey(redacted)")
    }

    // MARK: Origin offset

    /// Reference value computed independently with Python's hmac module:
    /// HMAC-SHA256(key 0x00…1f, "unhinged.grid-origin.v1" ‖ 0x00 ‖ uuid bytes ‖ epoch Int64 BE).
    func testOriginMatchesReferenceHMAC() {
        let five = GridOrigin.derive(key: key, user: user, epoch: 2900, edge: fiveKm)
        XCTAssertEqual(five, GridOrigin(eastMetres: 4514, northMetres: 4054))
        let twenty = GridOrigin.derive(
            key: key, user: user, epoch: 2900, edge: try! CellEdge(metres: 20_000))
        XCTAssertEqual(twenty, GridOrigin(eastMetres: 19514, northMetres: 9054))
    }

    func testOriginIsStableAndLiesInsideOneCell() {
        var rng = SplitMix64(seed: 18)
        for _ in 0..<500 {
            let edge = try! CellEdge(metres: Int.random(in: 5_000...100_000, using: &rng))
            let user = UUID.random(using: &rng)
            let epoch = Int.random(in: 0...10_000, using: &rng)
            let origin = GridOrigin.derive(key: key, user: user, epoch: epoch, edge: edge)
            XCTAssertEqual(
                origin, GridOrigin.derive(key: key, user: user, epoch: epoch, edge: edge))
            XCTAssertTrue((0..<edge.metres).contains(origin.eastMetres))
            XCTAssertTrue((0..<edge.metres).contains(origin.northMetres))
        }
    }

    /// Borders differ per user, per epoch and per key, so they cannot be learned once for all.
    func testOriginDiffersPerUserEpochAndKey() throws {
        var rng = SplitMix64(seed: 7)
        let otherKey = try GridKey(base64: Data(repeating: 1, count: 32).base64EncodedString())
        var perUser = Set<GridOrigin>(), perEpoch = Set<GridOrigin>(), perKey = 0
        for epoch in 0..<200 {
            let user = UUID.random(using: &rng)
            perUser.insert(GridOrigin.derive(key: key, user: user, epoch: 1, edge: fiveKm))
            perEpoch.insert(
                GridOrigin.derive(key: key, user: self.user, epoch: epoch, edge: fiveKm))
            if GridOrigin.derive(key: key, user: user, epoch: epoch, edge: fiveKm)
                != GridOrigin.derive(key: otherKey, user: user, epoch: epoch, edge: fiveKm)
            {
                perKey += 1
            }
        }
        // 200 draws from 25 million origins: a collision is possible but rare.
        XCTAssertGreaterThanOrEqual(perUser.count, 198)
        XCTAssertGreaterThanOrEqual(perEpoch.count, 198)
        XCTAssertGreaterThanOrEqual(perKey, 198)
    }

    /// Offsets cover the whole cell, not only a corner of it.
    func testOriginsSpreadOverTheCell() {
        var rng = SplitMix64(seed: 3)
        var quadrants = [Int](repeating: 0, count: 4)
        for _ in 0..<4_000 {
            let origin = GridOrigin.derive(
                key: key, user: UUID.random(using: &rng), epoch: 0, edge: fiveKm)
            quadrants[(origin.eastMetres < 2_500 ? 0 : 1) + (origin.northMetres < 2_500 ? 0 : 2)] +=
                1
        }
        // Expected 1000 each; 850...1150 is about ±5 standard deviations.
        for count in quadrants { XCTAssertTrue((850...1_150).contains(count), "\(quadrants)") }
    }

    // MARK: Snapping

    func testCellContainsItsPoint() throws {
        var rng = SplitMix64(seed: 42)
        for _ in 0..<2_000 {
            let edge = try CellEdge(metres: Int.random(in: 5_000...100_000, using: &rng))
            let origin = GridOrigin(
                eastMetres: Int.random(in: 0..<edge.metres, using: &rng),
                northMetres: Int.random(in: 0..<edge.metres, using: &rng))
            let point = PlanarPoint(
                easting: Double.random(in: 100_000...900_000, using: &rng),
                northing: Double.random(in: 0...9_400_000, using: &rng),
                projection: .utm(zone: 32, hemisphere: .north))
            let cell = try Grid.cell(containing: point, edge: edge, origin: origin)
            XCTAssertTrue(cell.contains(point))
            XCTAssertEqual(cell.maxEasting - cell.minEasting, Double(edge.metres))
            XCTAssertEqual(cell.maxNorthing - cell.minNorthing, Double(edge.metres))
        }
    }

    /// A point on a border belongs to the cell above or to the right (half-open cells).
    func testBorderPointsBelongToExactlyOneCell() throws {
        let origin = GridOrigin(eastMetres: 1_234, northMetres: 4_321)
        let projection = Projection.lv95
        let border = PlanarPoint(
            easting: 2_600_000 + 1_234, northing: 1_200_000 + 4_321, projection: projection)
        let cell = try Grid.cell(containing: border, edge: fiveKm, origin: origin)
        XCTAssertEqual(cell.minEasting, border.easting)
        XCTAssertEqual(cell.minNorthing, border.northing)

        let justBelow = PlanarPoint(
            easting: border.easting.nextDown, northing: border.northing.nextDown,
            projection: projection)
        let lower = try Grid.cell(containing: justBelow, edge: fiveKm, origin: origin)
        XCTAssertEqual(lower.column, cell.column - 1)
        XCTAssertEqual(lower.row, cell.row - 1)
        XCTAssertFalse(lower.contains(border))
        XCTAssertTrue(lower.isNeighbour(of: cell))
    }

    func testDifferentUsersSeeDifferentBorders() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        var rng = SplitMix64(seed: 11)
        var borders = Set<Double>()
        for _ in 0..<50 {
            let cell = try Grid.cell(
                containing: zurich, edge: fiveKm, key: key, user: UUID.random(using: &rng), epoch: 1
            )
            XCTAssertEqual(cell.projection, .lv95)
            borders.insert(cell.minEasting)
        }
        XCTAssertGreaterThanOrEqual(borders.count, 45)
    }

    func testNonFinitePlanarPointIsRejected() {
        for point in [
            PlanarPoint(easting: .nan, northing: 0, projection: .lv95),
            PlanarPoint(easting: 0, northing: .infinity, projection: .lv95),
            PlanarPoint(easting: 1e300, northing: 0, projection: .lv95),
        ] {
            XCTAssertThrowsError(
                try Grid.cell(containing: point, edge: fiveKm, origin: GridOrigin.zero)
            ) { error in
                XCTAssertEqual(error as? ProjectionError, .invalidCoordinate)
            }
        }
    }

    // MARK: Neighbours

    func testNeighbourhoodIsSymmetricAndHasEightCells() throws {
        var rng = SplitMix64(seed: 99)
        for _ in 0..<500 {
            let cell = Cell(
                projection: .utm(zone: Int.random(in: 1...60, using: &rng), hemisphere: .south),
                edge: try CellEdge(metres: Int.random(in: 5_000...100_000, using: &rng)),
                origin: GridOrigin(
                    eastMetres: 0, northMetres: Int.random(in: 0..<5_000, using: &rng)),
                column: Int.random(in: -10...200, using: &rng),
                row: Int.random(in: -10...2_000, using: &rng))
            let neighbours = cell.neighbours
            XCTAssertEqual(Set(neighbours).count, 8)
            XCTAssertFalse(neighbours.contains(cell))
            XCTAssertFalse(cell.isNeighbour(of: cell))
            for neighbour in neighbours {
                XCTAssertTrue(cell.isNeighbour(of: neighbour))
                XCTAssertTrue(neighbour.isNeighbour(of: cell))
                XCTAssertTrue(neighbour.neighbours.contains(cell))
            }
        }
    }

    /// Cells of different grids are never neighbours, even if they touch on the map.
    func testCellsOfDifferentGridsAreNotNeighbours() throws {
        let base = Cell(
            projection: .lv95, edge: fiveKm, origin: .zero, column: 520, row: 240)
        let others = [
            Cell(
                projection: .utm(zone: 32, hemisphere: .north), edge: fiveKm, origin: .zero,
                column: 520, row: 241),
            Cell(
                projection: .lv95, edge: try CellEdge(metres: 10_000), origin: .zero,
                column: 520, row: 241),
            Cell(
                projection: .lv95, edge: fiveKm, origin: GridOrigin(eastMetres: 1, northMetres: 0),
                column: 520, row: 241),
        ]
        for other in others { XCTAssertFalse(base.isNeighbour(of: other)) }
    }

    // MARK: Cell ID

    func testCellIDRoundTripsAndFitsRegionCellID() throws {
        var rng = SplitMix64(seed: 5)
        for _ in 0..<1_000 {
            let edge = try CellEdge(metres: Int.random(in: 5_000...100_000, using: &rng))
            let projection: Projection =
                Bool.random(using: &rng)
                ? .lv95
                : .utm(
                    zone: Int.random(in: 1...60, using: &rng),
                    hemisphere: Bool.random(using: &rng) ? .north : .south)
            let cell = Cell(
                projection: projection, edge: edge,
                origin: GridOrigin(
                    eastMetres: Int.random(in: 0..<edge.metres, using: &rng),
                    northMetres: Int.random(in: 0..<edge.metres, using: &rng)),
                column: Int.random(in: -1_000...1_000, using: &rng),
                row: Int.random(in: -1_000...2_100, using: &rng))
            let id = cell.id
            XCTAssertLessThanOrEqual(id.utf8.count, 64, id)  // RegionCellID.maxLength
            XCTAssertTrue(
                id.unicodeScalars.allSatisfy { $0.isASCII && !$0.properties.isWhitespace })
            XCTAssertEqual(Cell(id: id), cell)
        }
    }

    func testCellIDFormat() throws {
        let cell = Cell(
            projection: .utm(zone: 33, hemisphere: .north), edge: fiveKm,
            origin: GridOrigin(eastMetres: 4514, northMetres: 4054), column: -3, row: 1170)
        XCTAssertEqual(cell.id, "g1:u33n:5000:4514:4054:-3:1170")
        XCTAssertEqual(
            Cell(projection: .lv95, edge: fiveKm, origin: .zero, column: 1, row: 2).id,
            "g1:lv95:5000:0:0:1:2")
    }

    func testMalformedCellIDsAreRejected() {
        for id in [
            "", "g1", "g2:lv95:5000:0:0:1:2", "g1:lv95:5000:0:0:1", "g1:lv95:5000:0:0:1:2:3",
            "g1:u61n:5000:0:0:1:2", "g1:u0n:5000:0:0:1:2", "g1:u33x:5000:0:0:1:2",
            "g1:wgs84:5000:0:0:1:2", "g1:lv95:4999:0:0:1:2", "g1:lv95:5000:5000:0:1:2",
            "g1:lv95:5000:-1:0:1:2", "g1:lv95:5000:0:0:x:2", "g1:lv95:5000:0:0:1:+2",
            "g1:lv95:5000:0:0:1:99999999999", "g1:lv95:05000:0:0:1:2", "g1:lv95:5000:0:0:-0:2",
            " g1:lv95:5000:0:0:1:2",
        ] {
            XCTAssertNil(Cell(id: id), id)
        }
    }

    // MARK: Geography: round trip, poles, antimeridian

    func testCellCentreProjectsBackIntoTheSameCell() throws {
        var rng = SplitMix64(seed: 2026)
        for _ in 0..<1_000 {
            let point = try GeoPoint(
                latitude: Double.random(in: -79.9...83.9, using: &rng),
                longitude: Double.random(in: -180..<180, using: &rng))
            let cell = try Grid.cell(
                containing: point, edge: fiveKm, key: key, user: user, epoch: 3)
            let centre = try cell.centre()
            let again = try Grid.cell(
                containing: Projector.project(centre, using: cell.projection),
                edge: cell.edge, origin: cell.origin)
            XCTAssertEqual(again, cell)
        }
    }

    func testCornersAreValidPositions() throws {
        let edges = [fiveKm, try CellEdge(metres: 100_000)]
        for (lat, lon) in [(83.99, 10.0), (-79.99, -70.0), (0.0, 179.999), (0.0, -180.0)] {
            for edge in edges {
                let cell = try Grid.cell(
                    containing: GeoPoint(latitude: lat, longitude: lon), edge: edge, key: key,
                    user: user, epoch: 0)
                let corners = try cell.corners()
                XCTAssertEqual(corners.count, 4)
                for corner in corners {
                    XCTAssertTrue((-90...90).contains(corner.latitude))
                    XCTAssertTrue((-180..<180).contains(corner.longitude))
                }
            }
        }
    }

    /// A cell at the antimeridian has corners on both sides, wrapped to [-180, 180).
    func testAntimeridianCellWrapsLongitude() throws {
        let point = try GeoPoint(latitude: -17, longitude: 179.999)  // Fiji, UTM zone 60 S
        let planar = try Projector.project(point, using: .utm(zone: 60, hemisphere: .south))
        let cell = try Grid.cell(containing: planar, edge: fiveKm, origin: .zero)
        let shifted = Cell(
            projection: cell.projection, edge: cell.edge, origin: cell.origin,
            column: cell.column + 1, row: cell.row)
        let longitudes = try (cell.corners() + shifted.corners()).map(\.longitude)
        XCTAssertTrue(longitudes.contains { $0 > 179 })
        XCTAssertTrue(longitudes.contains { $0 < -179 })
    }

    /// UTM is defined for 80° S … 84° N; nearer the poles no cell is released.
    func testPolarPositionsAreRejected() throws {
        for lat in [84.0001, 89.9, 90, -80.0001, -90] {
            XCTAssertThrowsError(
                try Grid.cell(
                    containing: GeoPoint(latitude: lat, longitude: 0), edge: fiveKm, key: key,
                    user: user, epoch: 0)
            ) { error in
                XCTAssertEqual(error as? ProjectionError, .outsideSupportedArea)
            }
        }
    }
}

extension UUID {
    static func random(using rng: inout some RandomNumberGenerator) -> UUID {
        let a = rng.next(), b = rng.next()
        return withUnsafeBytes(of: (a, b)) { UUID(uuid: $0.load(as: uuid_t.self)) }
    }
}
