import Foundation
import XCTest

@testable import RegionKit

final class ProjectionTests: XCTestCase {
    // MARK: GeoPoint validation

    func testGeoPointRejectsOutOfRangeAndNonFinite() {
        for (lat, lon) in [
            (90.0001, 0.0), (-90.0001, 0.0), (0.0, 180.0001), (0.0, -180.0001),
            (.nan, 0.0), (0.0, .nan), (.infinity, 0.0), (0.0, -.infinity),
        ] {
            XCTAssertThrowsError(try GeoPoint(latitude: lat, longitude: lon)) { error in
                XCTAssertEqual(error as? ProjectionError, .invalidCoordinate)
            }
        }
    }

    func testGeoPointNormalisesLongitude180() throws {
        XCTAssertEqual(try GeoPoint(latitude: 0, longitude: 180).longitude, -180)
    }

    /// Raw positions must not leak through string interpolation into logs (L1).
    func testDescriptionsDoNotContainCoordinates() throws {
        let point = try GeoPoint(latitude: 47.376_543, longitude: 8.541_234)
        let planar = try Projector.project(point)
        for text in [
            "\(point)", String(reflecting: point), "\(planar)", String(reflecting: planar),
        ] {
            XCTAssertFalse(text.contains("47.37"), text)
            XCTAssertFalse(text.contains("8.54"), text)
            XCTAssertFalse(text.contains(String(Int(planar.easting))), text)
        }
    }

    // MARK: Projection choice

    func testSwissPositionsUseLV95() throws {
        let zurich = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let geneva = try GeoPoint(latitude: 46.2044, longitude: 6.1432)
        XCTAssertEqual(try Projector.projection(for: zurich), .lv95)
        XCTAssertEqual(try Projector.projection(for: geneva), .lv95)
    }

    func testOtherPositionsUseUTMZone() throws {
        XCTAssertEqual(
            try Projector.projection(for: GeoPoint(latitude: 52.52, longitude: 13.405)),
            .utm(zone: 33, hemisphere: .north))  // Berlin
        XCTAssertEqual(
            try Projector.projection(for: GeoPoint(latitude: -33.87, longitude: 151.21)),
            .utm(zone: 56, hemisphere: .south))  // Sydney
        XCTAssertEqual(
            try Projector.projection(for: GeoPoint(latitude: 0, longitude: -180)),
            .utm(zone: 1, hemisphere: .north))
        XCTAssertEqual(
            try Projector.projection(for: GeoPoint(latitude: 0, longitude: 179.999)),
            .utm(zone: 60, hemisphere: .north))
    }

    func testPolarRegionsAreRejected() {
        for lat in [84.0001, 89.9, 90.0, -80.0001, -90.0] {
            XCTAssertThrowsError(
                try Projector.projection(for: GeoPoint(latitude: lat, longitude: 10))
            ) {
                XCTAssertEqual($0 as? ProjectionError, .outsideSupportedArea)
            }
        }
    }

    // MARK: LV95 reference values (swisstopo)

    /// Example from swisstopo's "Approximate formulas for the transformation between
    /// Swiss projection coordinates and WGS84": E 2 700 000, N 1 100 000.
    func testLV95MatchesSwisstopoExample() throws {
        let point = try GeoPoint(
            latitude: dms(46, 2, 38.87), longitude: dms(8, 43, 49.79))
        let planar = try Projector.project(point, using: .lv95)
        XCTAssertEqual(planar.easting, 2_700_000, accuracy: 1)
        XCTAssertEqual(planar.northing, 1_100_000, accuracy: 1)

        let back = try Projector.unproject(
            PlanarPoint(easting: 2_700_000, northing: 1_100_000, projection: .lv95))
        XCTAssertLessThan(distanceMetres(back, point), 1)
    }

    // MARK: UTM reference values

    func testUTMCentralMeridianAtEquator() throws {
        let planar = try Projector.project(GeoPoint(latitude: 0, longitude: 3))
        XCTAssertEqual(planar.projection, .utm(zone: 31, hemisphere: .north))
        XCTAssertEqual(planar.easting, 500_000, accuracy: 0.001)
        XCTAssertEqual(planar.northing, 0, accuracy: 0.001)
    }

    func testUTMSouthernFalseNorthing() throws {
        let planar = try Projector.project(
            GeoPoint(latitude: -0.000_000_1, longitude: 3))
        XCTAssertEqual(planar.northing, 10_000_000, accuracy: 0.1)
    }

    /// WGS84 quarter meridian is 10 001 965.729 m.
    func testRectifyingRadiusGivesQuarterMeridian() {
        XCTAssertEqual(
            TransverseMercator.wgs84.rectifyingRadius * .pi / 2, 10_001_965.729, accuracy: 0.001)
    }

    /// On the central meridian, northing is k0 × meridian arc (45°: 4 984 944.378 m).
    func testUTMNorthingOnCentralMeridianAt45() throws {
        let planar = try Projector.project(GeoPoint(latitude: 45, longitude: 9))
        XCTAssertEqual(planar.easting, 500_000, accuracy: 0.001)
        XCTAssertEqual(planar.northing, 0.9996 * 4_984_944.378, accuracy: 0.01)
    }

    func testUTMIsSymmetricAboutCentralMeridianAndEquator() throws {
        // Zone 32, central meridian 9°.
        let east = try Projector.project(GeoPoint(latitude: 40, longitude: 11.5))
        let west = try Projector.project(GeoPoint(latitude: 40, longitude: 6.5))
        XCTAssertEqual(east.easting - 500_000, 500_000 - west.easting, accuracy: 0.001)
        XCTAssertEqual(east.northing, west.northing, accuracy: 0.001)

        let south = try Projector.project(GeoPoint(latitude: -40, longitude: 11.5))
        XCTAssertEqual(south.easting, east.easting, accuracy: 0.001)
        XCTAssertEqual(10_000_000 - south.northing, east.northing, accuracy: 0.001)
    }

    // MARK: Round trips (seeded)

    func testUTMRoundTripWithinOneMillimetre() throws {
        var rng = SplitMix64(seed: 17)
        for _ in 0..<5_000 {
            let point = try GeoPoint(
                latitude: Double.random(in: -80...84, using: &rng),
                longitude: Double.random(in: -180..<180, using: &rng))
            let back = try Projector.unproject(Projector.project(point))
            XCTAssertLessThan(distanceMetres(back, point), 0.001, "seed 17")
        }
    }

    /// A user near a zone edge may keep a neighbouring zone (step 18), so the
    /// series must also hold a few degrees outside the zone.
    func testUTMRoundTripOutsideOwnZone() throws {
        var rng = SplitMix64(seed: 1717)
        for _ in 0..<2_000 {
            let point = try GeoPoint(
                latitude: Double.random(in: -80...84, using: &rng),
                longitude: Double.random(in: 4...20, using: &rng))
            let planar = try Projector.project(
                point, using: .utm(zone: 32, hemisphere: point.latitude >= 0 ? .north : .south))
            XCTAssertLessThan(
                distanceMetres(try Projector.unproject(planar), point), 0.001, "seed 1717")
        }
    }

    /// The swisstopo formulas are about 1 m accurate in each direction, but the
    /// errors add up on a round trip: measured 2.4 m inside Switzerland, 4.3 m
    /// at the box corners, 13.6 m at the edge of the margin. All far below the
    /// 5 km minimum cell edge.
    func testLV95RoundTripInsideSwissBounds() throws {
        XCTAssertLessThan(try worstLV95RoundTrip(seed: 95, margin: 0), 5, "seed 95")
    }

    func testLV95RoundTripInsideBorderMargin() throws {
        XCTAssertLessThan(
            try worstLV95RoundTrip(seed: 96, margin: Projector.lv95Margin), 20, "seed 96")
    }

    private func worstLV95RoundTrip(seed: UInt64, margin: Double) throws -> Double {
        var rng = SplitMix64(seed: seed)
        let lat = Projector.swissBounds.latitude, lon = Projector.swissBounds.longitude
        var worst = 0.0
        for _ in 0..<5_000 {
            let point = try GeoPoint(
                latitude: Double.random(
                    in: lat.lowerBound - margin...lat.upperBound + margin, using: &rng),
                longitude: Double.random(
                    in: lon.lowerBound - margin...lon.upperBound + margin, using: &rng))
            let back = try Projector.unproject(Projector.project(point, using: .lv95))
            worst = max(worst, distanceMetres(back, point))
        }
        return worst
    }

    func testLV95AndUTMAgreeOnDistances() throws {
        // Two Swiss points ~40 km apart: planar distance in both projections
        // must agree with each other to well under a cell edge.
        let a = try GeoPoint(latitude: 47.3769, longitude: 8.5417)
        let b = try GeoPoint(latitude: 47.0502, longitude: 8.3093)
        let utm = Projection.utm(zone: 32, hemisphere: .north)
        let dLV95 = planarDistance(
            try Projector.project(a, using: .lv95), try Projector.project(b, using: .lv95))
        let dUTM = planarDistance(
            try Projector.project(a, using: utm), try Projector.project(b, using: utm))
        XCTAssertEqual(dLV95, dUTM, accuracy: 0.001 * dUTM)
        XCTAssertEqual(dUTM, distanceMetres(a, b), accuracy: 0.001 * dUTM)
    }

    func testUnprojectRejectsNonFinite() {
        XCTAssertThrowsError(
            try Projector.unproject(PlanarPoint(easting: .nan, northing: 0, projection: .lv95)))
    }

    func testProjectingTooFarFromLV95AreaIsRejected() throws {
        XCTAssertThrowsError(
            try Projector.project(GeoPoint(latitude: 52.52, longitude: 13.405), using: .lv95)
        ) {
            XCTAssertEqual($0 as? ProjectionError, .outsideSupportedArea)
        }
    }

    // MARK: Helpers

    private func dms(_ d: Double, _ m: Double, _ s: Double) -> Double { d + m / 60 + s / 3600 }

    private func planarDistance(_ a: PlanarPoint, _ b: PlanarPoint) -> Double {
        hypot(a.easting - b.easting, a.northing - b.northing)
    }

    /// Haversine on a 6 371 km sphere; good enough to compare sub-metre errors.
    private func distanceMetres(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let rad = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * rad
        var dLon = (b.longitude - a.longitude) * rad
        if dLon > .pi { dLon -= 2 * .pi } else if dLon < -.pi { dLon += 2 * .pi }
        let h =
            sin(dLat / 2) * sin(dLat / 2)
            + cos(a.latitude * rad) * cos(b.latitude * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
}

/// Deterministic RNG so failures can be replayed from the seed.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
