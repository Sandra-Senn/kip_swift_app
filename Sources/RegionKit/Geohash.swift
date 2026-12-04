import Foundation

/// Geohash, used only as a spatial index and for neighbour lookup (exposé
/// Appendix G). It is never the released region: its cells are fixed for
/// everyone and their size depends on latitude. The public API therefore
/// builds geohashes only from a released `Cell`, never from a raw position,
/// so a user's position cannot end up in an index column.
public struct Geohash: Sendable, Hashable {
    public static let precisions = 1...12

    /// Base32 text, e.g. `u0qjd2`.
    public let rawValue: String

    /// Returns nil unless `rawValue` has 1–12 characters of the geohash alphabet.
    public init?(_ rawValue: String) {
        guard Self.precisions.contains(rawValue.utf8.count),
            rawValue.utf8.allSatisfy({ Self.values[Int($0)] >= 0 })
        else { return nil }
        self.rawValue = rawValue
    }

    public var precision: Int { rawValue.utf8.count }

    // MARK: Released cells only

    /// The geohash of the centre of `cell`, for an index column.
    public static func index(of cell: Cell, precision: Int) throws -> Geohash {
        try encode(cell.centre(), precision: precision)
    }

    /// The geohashes covering every point within `radiusMetres` of the centre
    /// of `cell` (on a sphere), for a candidate lookup. The caller filters
    /// the candidates exactly afterwards.
    public static func covering(
        around cell: Cell, radiusMetres: Double, precision: Int
    ) throws -> Set<Geohash> {
        try covering(centre: cell.centre(), radiusMetres: radiusMetres, precision: precision)
    }

    // MARK: Encoding

    static let alphabet = Array("0123456789bcdefghjkmnpqrstuvwxyz".utf8)
    /// Character value by ASCII code, -1 if not in the alphabet.
    static let values: [Int] = {
        var table = [Int](repeating: -1, count: 256)
        for (value, char) in alphabet.enumerated() { table[Int(char)] = value }
        return table
    }()

    static func bits(precision: Int) -> (longitude: Int, latitude: Int) {
        ((5 * precision + 1) / 2, 5 * precision / 2)
    }

    /// Integer encoding: the cell's column and row are computed directly and
    /// their bits interleaved (longitude first), so bounds are exact.
    /// Latitude 90 falls into the top row, as in the usual bisection encoder.
    static func encode(_ point: GeoPoint, precision: Int) throws(GeohashError) -> Geohash {
        guard precisions.contains(precision) else { throw .invalidPrecision }
        let (lonBits, latBits) = bits(precision: precision)
        let column = index(of: point.longitude + 180, span: 360, bits: lonBits)
        let row = index(of: point.latitude + 90, span: 180, bits: latBits)
        return Geohash(column: column, row: row, precision: precision)
    }

    private static func index(of offset: Double, span: Double, bits: Int) -> Int {
        let count = 1 << bits
        return min(count - 1, max(0, Int((offset / span * Double(count)).rounded(.down))))
    }

    /// Interleaves the bits of `column` and `row`, most significant first.
    private init(column: Int, row: Int, precision: Int) {
        let (lonBits, latBits) = Self.bits(precision: precision)
        var lon = lonBits, lat = latBits
        var chars: [UInt8] = []
        var value = 0
        for bit in 0..<(5 * precision) {
            let next: Int
            if bit % 2 == 0 {
                lon -= 1
                next = (column >> lon) & 1
            } else {
                lat -= 1
                next = (row >> lat) & 1
            }
            value = value << 1 | next
            if bit % 5 == 4 {
                chars.append(Self.alphabet[value])
                value = 0
            }
        }
        rawValue = String(decoding: chars, as: UTF8.self)
    }

    /// Column (longitude) and row (latitude) of this cell.
    var columnAndRow: (column: Int, row: Int) {
        var column = 0, row = 0, bit = 0
        for char in rawValue.utf8 {
            let value = Self.values[Int(char)]
            for shift in stride(from: 4, through: 0, by: -1) {
                let next = (value >> shift) & 1
                if bit % 2 == 0 { column = column << 1 | next } else { row = row << 1 | next }
                bit += 1
            }
        }
        return (column, row)
    }

    var cellSize: (longitude: Double, latitude: Double) {
        let (lonBits, latBits) = Self.bits(precision: precision)
        return (360 / Double(1 << lonBits), 180 / Double(1 << latBits))
    }

    var longitudes: Range<Double> {
        let lower = -180 + Double(columnAndRow.column) * cellSize.longitude
        return lower..<(lower + cellSize.longitude)
    }

    var latitudes: Range<Double> {
        let lower = -90 + Double(columnAndRow.row) * cellSize.latitude
        return lower..<(lower + cellSize.latitude)
    }

    /// True if `point` encodes to this geohash.
    func contains(_ point: GeoPoint) -> Bool {
        (try? Self.encode(point, precision: precision)) == self
    }

    // MARK: Neighbours

    /// The up to 8 cells around this one, same precision. Longitude wraps at
    /// the antimeridian; there is no neighbour beyond a pole, so cells in the
    /// top or bottom row have 5.
    public var neighbours: [Geohash] {
        let (column, row) = columnAndRow
        let (lonBits, latBits) = Self.bits(precision: precision)
        let columns = 1 << lonBits, rows = 1 << latBits
        var result: [Geohash] = []
        for dr in -1...1 {
            let r = row + dr
            guard (0..<rows).contains(r) else { continue }
            for dc in -1...1 where dc != 0 || dr != 0 {
                let c = (column + dc + columns) % columns
                result.append(Geohash(column: c, row: r, precision: precision))
            }
        }
        return result
    }

    // MARK: Covering

    /// Mean Earth radius (IUGG), for the spherical cap.
    static let earthRadiusMetres = 6_371_008.8
    /// Largest radius accepted; well above R_max = 100 km plus jitter.
    static let maximumRadiusMetres = 1_000_000.0
    /// Upper bound on the size of a cover; choose a coarser precision for large radii.
    static let maximumCells = 4_096

    /// All cells meeting the bounding box of the spherical cap of
    /// `radiusMetres` around `centre`. The cap spans latitudes φ ± δ and, if
    /// it contains no pole, longitudes λ ± asin(sin δ / cos φ).
    static func covering(
        centre: GeoPoint, radiusMetres: Double, precision: Int
    ) throws(GeohashError) -> Set<Geohash> {
        guard precisions.contains(precision) else { throw .invalidPrecision }
        guard radiusMetres.isFinite, (0...maximumRadiusMetres).contains(radiusMetres) else {
            throw .invalidRadius
        }
        let delta = radiusMetres / earthRadiusMetres
        let margin = 1e-9  // degrees, against rounding at the box edge
        let deltaDegrees = delta * 180 / .pi + margin
        let south = max(-90, centre.latitude - deltaDegrees)
        let north = min(90, centre.latitude + deltaDegrees)

        let (lonBits, latBits) = bits(precision: precision)
        let columns = 1 << lonBits
        let firstRow = index(of: south + 90, span: 180, bits: latBits)
        let lastRow = index(of: north + 90, span: 180, bits: latBits)

        var firstColumn = 0, columnCount = columns
        // The cap contains a pole exactly when δ ≥ 90° − |φ|, i.e. sin δ ≥ cos φ;
        // then it spans all longitudes.
        let ratio = sin(delta) / cos(centre.latitude * .pi / 180)
        if ratio < 1 {
            let dLon = asin(ratio) * 180 / .pi + margin
            let width = 360 / Double(columns)
            firstColumn = Int(((centre.longitude - dLon + 180) / width).rounded(.down))
            let lastColumn = Int(((centre.longitude + dLon + 180) / width).rounded(.down))
            columnCount = min(columns, lastColumn - firstColumn + 1)
        }

        let rowCount = lastRow - firstRow + 1
        guard rowCount * columnCount <= maximumCells else { throw .tooManyCells }
        var result = Set<Geohash>()
        for row in firstRow...lastRow {
            for k in 0..<columnCount {
                let column = ((firstColumn + k) % columns + columns) % columns
                result.insert(Geohash(column: column, row: row, precision: precision))
            }
        }
        return result
    }
}

public enum GeohashError: Error, Equatable {
    /// Precision outside 1...12.
    case invalidPrecision
    /// Radius negative, not finite or above 1000 km.
    case invalidRadius
    /// The cover would have more than 4096 cells; use a coarser precision.
    case tooManyCells
}
