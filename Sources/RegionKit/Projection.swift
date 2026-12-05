import Foundation

/// A WGS84 position in degrees. It is a raw user position: keep it in memory
/// only, never store or log it (exposé Appendix G, test L1).
public struct GeoPoint: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double

    /// Longitude 180 is normalised to -180 so each meridian has one value.
    public init(latitude: Double, longitude: Double) throws(ProjectionError) {
        guard latitude.isFinite, longitude.isFinite,
            (-90...90).contains(latitude), (-180...180).contains(longitude)
        else { throw .invalidCoordinate }
        self.latitude = latitude
        self.longitude = longitude == 180 ? -180 : longitude
    }
}

/// A position in a local metric projection, in metres. As precise as the
/// raw position, so the same rules apply.
public struct PlanarPoint: Sendable, Equatable {
    public let easting: Double
    public let northing: Double
    public let projection: Projection

    public init(easting: Double, northing: Double, projection: Projection) {
        self.easting = easting
        self.northing = northing
        self.projection = projection
    }
}

public enum Hemisphere: Sendable, Hashable {
    case north, south
}

public enum Projection: Sendable, Hashable {
    /// Swiss LV95 (CH1903+), swisstopo approximate formulas (about 1 m).
    case lv95
    /// UTM, zone 1...60. Southern hemisphere uses false northing 10 000 km.
    case utm(zone: Int, hemisphere: Hemisphere)
}

public enum ProjectionError: Error, Equatable {
    case invalidCoordinate
    /// UTM is defined for 80° S ... 84° N; LV95 only around Switzerland.
    case outsideSupportedArea
}

public enum Projector {
    /// Switzerland and Liechtenstein, as a bounding box. Positions inside get LV95.
    public static let swissBounds = (latitude: 45.82...47.81, longitude: 5.96...10.49)

    /// LV95 may still be used this far around Switzerland, so a user near the
    /// border can keep one grid (step 18). Error stays within a few metres.
    static let lv95Margin = 1.0

    static let utmLatitudes = -80.0...84.0

    /// The default projection for a position: LV95 in Switzerland, UTM elsewhere.
    public static func projection(for point: GeoPoint) throws(ProjectionError) -> Projection {
        guard utmLatitudes.contains(point.latitude) else { throw .outsideSupportedArea }
        if swissBounds.latitude.contains(point.latitude),
            swissBounds.longitude.contains(point.longitude)
        {
            return .lv95
        }
        return try utm(for: point)
    }

    /// The UTM zone of a position, also inside Switzerland (for comparing
    /// cells of different projections in one plane, step 22).
    static func utm(for point: GeoPoint) throws(ProjectionError) -> Projection {
        guard utmLatitudes.contains(point.latitude) else { throw .outsideSupportedArea }
        let zone = min(60, Int(((point.longitude + 180) / 6).rounded(.down)) + 1)
        return .utm(zone: zone, hemisphere: point.latitude >= 0 ? .north : .south)
    }

    public static func project(_ point: GeoPoint) throws(ProjectionError) -> PlanarPoint {
        try project(point, using: projection(for: point))
    }

    public static func project(
        _ point: GeoPoint, using projection: Projection
    ) throws(ProjectionError) -> PlanarPoint {
        switch projection {
        case .lv95:
            guard isNearSwitzerland(point) else { throw .outsideSupportedArea }
            let (e, n) = SwissProjection.forward(
                latitude: point.latitude, longitude: point.longitude)
            return PlanarPoint(easting: e, northing: n, projection: projection)
        case .utm(let zone, let hemisphere):
            guard (1...60).contains(zone), utmLatitudes.contains(point.latitude) else {
                throw .outsideSupportedArea
            }
            let (x, y) = TransverseMercator.wgs84.forward(
                latitude: point.latitude,
                longitude: point.longitude,
                centralMeridian: centralMeridian(zone: zone))
            let falseNorthing = hemisphere == .south ? 10_000_000.0 : 0
            return PlanarPoint(
                easting: 500_000 + x, northing: y + falseNorthing, projection: projection)
        }
    }

    public static func unproject(_ planar: PlanarPoint) throws(ProjectionError) -> GeoPoint {
        guard planar.easting.isFinite, planar.northing.isFinite else { throw .invalidCoordinate }
        switch planar.projection {
        case .lv95:
            let (lat, lon) = SwissProjection.inverse(
                easting: planar.easting, northing: planar.northing)
            return try GeoPoint(latitude: lat, longitude: lon)
        case .utm(let zone, let hemisphere):
            guard (1...60).contains(zone) else { throw .outsideSupportedArea }
            let falseNorthing = hemisphere == .south ? 10_000_000.0 : 0
            let (lat, lon) = TransverseMercator.wgs84.inverse(
                x: planar.easting - 500_000,
                y: planar.northing - falseNorthing,
                centralMeridian: centralMeridian(zone: zone))
            return try GeoPoint(latitude: lat, longitude: wrapLongitude(lon))
        }
    }

    static func centralMeridian(zone: Int) -> Double { Double(zone) * 6 - 183 }

    static func isNearSwitzerland(_ point: GeoPoint) -> Bool {
        let lat = swissBounds.latitude, lon = swissBounds.longitude
        return (lat.lowerBound - lv95Margin...lat.upperBound + lv95Margin).contains(point.latitude)
            && (lon.lowerBound - lv95Margin...lon.upperBound + lv95Margin).contains(point.longitude)
    }

    static func wrapLongitude(_ lon: Double) -> Double {
        var result = lon.truncatingRemainder(dividingBy: 360)
        if result >= 180 { result -= 360 } else if result < -180 { result += 360 }
        return result
    }
}

// Raw and projected positions must not end up in logs by accident (L1).
extension GeoPoint: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "GeoPoint(redacted)" }
    public var debugDescription: String { description }
}

extension PlanarPoint: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "PlanarPoint(\(projection), redacted)" }
    public var debugDescription: String { description }
}
