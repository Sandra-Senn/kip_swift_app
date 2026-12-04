import Foundation
import XCTest

@testable import RegionKit

/// Step 19: geohash, used only as a spatial index and for neighbour lookup,
/// never as the released region (exposé Appendix G).
final class GeohashTests: XCTestCase {
    // MARK: Encoding

    /// The first two are the published examples; all were cross-checked with an
    /// independent float-bisection implementation in Python.
    func testReferenceVectors() throws {
        for (lat, lon, precision, expected) in [
            (57.64911, 10.40744, 11, "u4pruydqqvj"), (42.6, -5.6, 5, "ezs42"),
            (47.3769, 8.5417, 6, "u0qjd2"), (-33.87, 151.21, 7, "r3gx2f5"),
            (0, -180, 4, "8000"), (90, 0, 3, "upb"), (-90, -180, 2, "00"),
            (-17, 179.999, 5, "ruzzr"),
        ] {
            let point = try GeoPoint(latitude: lat, longitude: lon)
            XCTAssertEqual(try Geohash.encode(point, precision: precision).rawValue, expected)
        }
    }

    func testDecodedBoundsContainThePointAndHaveTheExpectedSize() throws {
        var rng = SplitMix64(seed: 19)
        for _ in 0..<2_000 {
            let point = try GeoPoint(
                latitude: Double.random(in: -90...90, using: &rng),
                longitude: Double.random(in: -180..<180, using: &rng))
            let precision = Int.random(in: 1...12, using: &rng)
            let hash = try Geohash.encode(point, precision: precision)
            XCTAssertEqual(hash.precision, precision)
            XCTAssertTrue(hash.contains(point), hash.rawValue)
            let lonBits = (5 * precision + 1) / 2, latBits = 5 * precision / 2
            XCTAssertEqual(
                hash.longitudes.upperBound - hash.longitudes.lowerBound,
                360 / pow(2, Double(lonBits)))
            XCTAssertEqual(
                hash.latitudes.upperBound - hash.latitudes.lowerBound, 180 / pow(2, Double(latBits))
            )
        }
    }

    /// A finer geohash always starts with the coarser one.
    func testLongerPrecisionExtendsThePrefix() throws {
        var rng = SplitMix64(seed: 20)
        for _ in 0..<500 {
            let point = try GeoPoint(
                latitude: Double.random(in: -90...90, using: &rng),
                longitude: Double.random(in: -180..<180, using: &rng))
            let full = try Geohash.encode(point, precision: 12).rawValue
            for precision in 1...11 {
                XCTAssertEqual(
                    try Geohash.encode(point, precision: precision).rawValue,
                    String(full.prefix(precision)))
            }
        }
    }

    func testParsingAcceptsOnlyValidGeohashes() {
        XCTAssertEqual(Geohash("u0qjd2")?.precision, 6)
        XCTAssertEqual(Geohash("0123456789bc")?.precision, 12)
        for text in ["", "a", "i", "l", "o", "U0QJD2", "u0qj d2", "u0qjd2u0qjd2u", "ü"] {
            XCTAssertNil(Geohash(text), text)
        }
    }

    func testInvalidPrecisionIsRejected() throws {
        let point = try GeoPoint(latitude: 0, longitude: 0)
        for precision in [-1, 0, 13] {
            XCTAssertThrowsError(try Geohash.encode(point, precision: precision)) { error in
                XCTAssertEqual(error as? GeohashError, .invalidPrecision)
            }
        }
    }

    // MARK: Neighbours

    func testNeighboursAreSymmetricAdjacentAndOfTheSamePrecision() throws {
        var rng = SplitMix64(seed: 21)
        for _ in 0..<1_000 {
            let hash = try Geohash.encode(
                GeoPoint(
                    latitude: Double.random(in: -90...90, using: &rng),
                    longitude: Double.random(in: -180..<180, using: &rng)),
                precision: Int.random(in: 1...9, using: &rng))
            let neighbours = hash.neighbours
            XCTAssertEqual(Set(neighbours).count, neighbours.count)
            XCTAssertFalse(neighbours.contains(hash))
            let atPole = hash.latitudes.upperBound == 90 || hash.latitudes.lowerBound == -90
            XCTAssertEqual(neighbours.count, atPole ? 5 : 8, hash.rawValue)
            for neighbour in neighbours {
                XCTAssertEqual(neighbour.precision, hash.precision)
                XCTAssertTrue(
                    neighbour.neighbours.contains(hash), "\(hash.rawValue) ↔ \(neighbour.rawValue)")
                XCTAssertTrue(touches(hash, neighbour), "\(hash.rawValue) ↔ \(neighbour.rawValue)")
            }
        }
    }

    func testNeighboursWrapAcrossTheAntimeridian() throws {
        let east = try Geohash.encode(GeoPoint(latitude: -17, longitude: 179.999), precision: 5)
        let west = try Geohash.encode(GeoPoint(latitude: -17, longitude: -179.999), precision: 5)
        XCTAssertEqual(east.longitudes.upperBound, 180)
        XCTAssertEqual(west.longitudes.lowerBound, -180)
        XCTAssertTrue(east.neighbours.contains(west))
        XCTAssertTrue(west.neighbours.contains(east))
    }

    func testPolarCellsHaveNoNeighbourBeyondThePole() throws {
        let north = try Geohash.encode(GeoPoint(latitude: 90, longitude: 10), precision: 4)
        let south = try Geohash.encode(GeoPoint(latitude: -90, longitude: 10), precision: 4)
        XCTAssertEqual(north.neighbours.count, 5)
        XCTAssertEqual(south.neighbours.count, 5)
        XCTAssertTrue(
            north.neighbours.allSatisfy { $0.latitudes.lowerBound <= north.latitudes.lowerBound })
        XCTAssertTrue(
            south.neighbours.allSatisfy { $0.latitudes.upperBound >= south.latitudes.upperBound })
    }

    /// Precision 1 has 4 rows of 8 cells; a top-row cell has 5 neighbours.
    func testCoarsestPrecisionNeighbours() throws {
        let hash = try XCTUnwrap(Geohash("u"))  // 45…90° N, 0…45° E
        XCTAssertEqual(Set(hash.neighbours.map(\.rawValue)), ["g", "v", "s", "t", "e"])
    }

    // MARK: Covering

    /// Every point within the radius has its geohash in the cover, including
    /// near the poles and the antimeridian.
    func testCoverContainsEveryPointWithinTheRadius() throws {
        var rng = SplitMix64(seed: 22)
        let centres = [
            (47.3769, 8.5417), (-17, 179.99), (0, -180), (83.9, 30), (-79.9, -60), (89.95, 0),
        ]
        for (lat, lon) in centres {
            for _ in 0..<20 {
                let centre = try GeoPoint(latitude: lat, longitude: lon)
                let radius = Double.random(in: 1_000...150_000, using: &rng)
                // A cap around the pole spans every column; precision 4 would exceed 4096 cells.
                let precision = lat > 85 ? 3 : Int.random(in: 3...4, using: &rng)
                let cover = try Geohash.covering(
                    centre: centre, radiusMetres: radius, precision: precision)
                for _ in 0..<200 {
                    let point = destination(
                        from: centre, bearing: Double.random(in: 0..<360, using: &rng),
                        metres: radius * Double.random(in: 0...1, using: &rng).squareRoot())
                    let hash = try Geohash.encode(point, precision: precision)
                    XCTAssertTrue(
                        cover.contains(hash), "\(lat),\(lon) r=\(Int(radius)) p=\(precision)")
                }
            }
        }
    }

    /// The cover is not much larger than the circle (bounding box of cells).
    func testCoverIsTight() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let cover = try Geohash.covering(centre: zurich, radiusMetres: 20_000, precision: 5)
        // 40 km box at 47° N, precision 5: cells 3.3 km wide and 4.9 km tall,
        // so 13–14 columns × 9–10 rows.
        XCTAssertGreaterThanOrEqual(cover.count, 13 * 9)
        XCTAssertLessThanOrEqual(cover.count, 14 * 10)
    }

    func testCoverReachingAPoleSpansAllLongitudes() throws {
        let cover = try Geohash.covering(
            centre: GeoPoint(latitude: 89.5, longitude: 0), radiusMetres: 100_000, precision: 2)
        let topRow = Set(cover.filter { $0.latitudes.upperBound == 90 })
        XCTAssertEqual(topRow.count, 32)  // precision 2 has 32 columns of 11.25°
    }

    func testCoverRejectsBadInput() throws {
        let point = try GeoPoint(latitude: 0, longitude: 0)
        for radius in [-1, .nan, .infinity, 1_000_001] {
            XCTAssertThrowsError(
                try Geohash.covering(centre: point, radiusMetres: radius, precision: 4)
            ) { error in
                XCTAssertEqual(error as? GeohashError, .invalidRadius)
            }
        }
        XCTAssertThrowsError(
            try Geohash.covering(centre: point, radiusMetres: 100_000, precision: 9)
        ) { error in
            XCTAssertEqual(error as? GeohashError, .tooManyCells)
        }
    }

    // MARK: Only released cells are indexed

    func testIndexOfACellIsTheGeohashOfItsCentre() throws {
        let key = try GridKey(base64: Data(0..<32).base64EncodedString())
        let cell = try Grid.cell(
            containing: GeoPoint(latitude: 47.3769, longitude: 8.5417), edge: CellEdge.minimum,
            key: key,
            user: UUID(), epoch: 1)
        XCTAssertEqual(
            try Geohash.index(of: cell, precision: 5),
            try Geohash.encode(cell.centre(), precision: 5))
        let cover = try Geohash.covering(around: cell, radiusMetres: 20_000, precision: 5)
        XCTAssertEqual(
            cover, try Geohash.covering(centre: cell.centre(), radiusMetres: 20_000, precision: 5))
    }

    // MARK: Helpers

    /// True if the two cells share an edge or a corner (longitude wraps).
    private func touches(_ a: Geohash, _ b: Geohash) -> Bool {
        let latTouch =
            a.latitudes.lowerBound <= b.latitudes.upperBound
            && b.latitudes.lowerBound <= a.latitudes.upperBound
        func overlaps(_ shift: Double) -> Bool {
            a.longitudes.lowerBound <= b.longitudes.upperBound + shift
                && b.longitudes.lowerBound + shift <= a.longitudes.upperBound
        }
        return latTouch && (overlaps(0) || overlaps(360) || overlaps(-360))
    }

    /// Point at `metres` along a great circle from `start` (sphere, mean Earth radius).
    private func destination(from start: GeoPoint, bearing: Double, metres: Double) -> GeoPoint {
        let delta = metres / Geohash.earthRadiusMetres
        let theta = bearing * .pi / 180
        let phi1 = start.latitude * .pi / 180, lambda1 = start.longitude * .pi / 180
        let phi2 = asin(sin(phi1) * cos(delta) + cos(phi1) * sin(delta) * cos(theta))
        let lambda2 =
            lambda1 + atan2(sin(theta) * sin(delta) * cos(phi1), cos(delta) - sin(phi1) * sin(phi2))
        var lon = lambda2 * 180 / .pi
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return try! GeoPoint(latitude: min(90, max(-90, phi2 * 180 / .pi)), longitude: lon)
    }
}
