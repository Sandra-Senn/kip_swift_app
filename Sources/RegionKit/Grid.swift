import Crypto
import Foundation

/// Km grid with a per-user, per-epoch origin offset (exposé Appendix G, step 3).
///
/// A cell is a square of edge `c` in the local metric projection (LV95 or a UTM
/// zone). Its borders are shifted by an offset derived from
/// HMAC(K, userId ‖ epoch), so they differ per user and cannot be learned once
/// for all by walking over them.
public enum Grid {
    /// The cell of `point` in the grid of `user` for `epoch`, in the default
    /// projection of the point (LV95 in Switzerland, UTM elsewhere).
    public static func cell(
        containing point: GeoPoint, edge: CellEdge, key: GridKey, user: UUID, epoch: Int
    ) throws(ProjectionError) -> Cell {
        let origin = GridOrigin.derive(key: key, user: user, epoch: epoch, edge: edge)
        return try cell(containing: Projector.project(point), edge: edge, origin: origin)
    }

    /// The cell of `point` in the grid given by `edge` and `origin`. Cells are
    /// half-open: a point on a border belongs to the cell east or north of it.
    public static func cell(
        containing point: PlanarPoint, edge: CellEdge, origin: GridOrigin
    ) throws(ProjectionError) -> Cell {
        guard point.easting.isFinite, point.northing.isFinite,
            abs(point.easting) <= maximumPlanarMagnitude,
            abs(point.northing) <= maximumPlanarMagnitude
        else { throw .invalidCoordinate }
        let size = Double(edge.metres)
        let column = ((point.easting - Double(origin.eastMetres)) / size).rounded(.down)
        let row = ((point.northing - Double(origin.northMetres)) / size).rounded(.down)
        return Cell(
            projection: point.projection, edge: edge, origin: origin,
            column: Int(column), row: Int(row))
    }

    /// Far beyond any LV95 or UTM value (largest UTM northing is 10 000 km);
    /// keeps cell indices small enough for the cell ID.
    static let maximumPlanarMagnitude = 100_000_000.0
}

public enum GridError: Error, Equatable {
    /// The cell edge is below c_min or above `CellEdge.maximum`.
    case invalidCellEdge
    /// The key is shorter than 32 bytes or not valid base64.
    case invalidKey
}

/// Cell edge c in whole metres, c_min ≤ c ≤ 100 km. Users may only raise it.
public struct CellEdge: Sendable, Hashable {
    public static let minimum = CellEdge(unchecked: Int(RegionKit.minimumCellEdgeKm * 1_000))
    /// Matches the largest slider reach R_max = 100 km; a coarser cell would
    /// be larger than any query.
    public static let maximum = CellEdge(unchecked: 100_000)

    public let metres: Int

    public init(metres: Int) throws(GridError) {
        guard (Self.minimum.metres...Self.maximum.metres).contains(metres) else {
            throw .invalidCellEdge
        }
        self.metres = metres
    }

    private init(unchecked metres: Int) { self.metres = metres }
}

/// The server-side secret K (`REGION_HMAC_KEY`), at least 32 bytes.
public struct GridKey: Sendable {
    let key: SymmetricKey

    public init(_ key: SymmetricKey) throws(GridError) {
        guard key.bitCount >= 256 else { throw .invalidKey }
        self.key = key
    }

    public init(base64: String) throws(GridError) {
        guard let data = Data(base64Encoded: base64) else { throw .invalidKey }
        try self.init(SymmetricKey(data: data))
    }
}

// The key must never end up in logs.
extension GridKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "GridKey(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// Offset of the grid origin from the projection's origin, in whole metres,
/// each in 0..<edge.
public struct GridOrigin: Sendable, Hashable {
    public static let zero = GridOrigin(eastMetres: 0, northMetres: 0)

    public let eastMetres: Int
    public let northMetres: Int

    public init(eastMetres: Int, northMetres: Int) {
        self.eastMetres = eastMetres
        self.northMetres = northMetres
    }

    /// HMAC-SHA256(K, "unhinged.grid-origin.v1" ‖ 0x00 ‖ user UUID (16 bytes) ‖
    /// epoch (Int64, big-endian)). The first 8 bytes give the east offset, the
    /// next 8 the north offset, each modulo the edge. The label keeps this use
    /// of K apart from others (e.g. the radius jitter, step 22); all parts have
    /// a fixed length, so different inputs cannot give the same message.
    public static func derive(key: GridKey, user: UUID, epoch: Int, edge: CellEdge) -> GridOrigin {
        var message = Data("unhinged.grid-origin.v1".utf8)
        message.append(0)
        withUnsafeBytes(of: user.uuid) { message.append(contentsOf: $0) }
        withUnsafeBytes(of: Int64(epoch).bigEndian) { message.append(contentsOf: $0) }
        let mac = Array(HMAC<SHA256>.authenticationCode(for: message, using: key.key))
        func word(_ bytes: ArraySlice<UInt8>) -> UInt64 {
            bytes.reduce(0) { $0 << 8 | UInt64($1) }
        }
        // Modulo bias is below 1e-13 for edges up to 100 km.
        let size = UInt64(edge.metres)
        return GridOrigin(
            eastMetres: Int(word(mac[0..<8]) % size), northMetres: Int(word(mac[8..<16]) % size))
    }
}

/// One cell of a shifted km grid. This is what is released about a user; it
/// never holds the position it was computed from.
public struct Cell: Sendable, Hashable {
    public let projection: Projection
    public let edge: CellEdge
    public let origin: GridOrigin
    public let column: Int
    public let row: Int

    public init(projection: Projection, edge: CellEdge, origin: GridOrigin, column: Int, row: Int) {
        self.projection = projection
        self.edge = edge
        self.origin = origin
        self.column = column
        self.row = row
    }

    public var minEasting: Double { Double(column * edge.metres + origin.eastMetres) }
    public var minNorthing: Double { Double(row * edge.metres + origin.northMetres) }
    public var maxEasting: Double { minEasting + Double(edge.metres) }
    public var maxNorthing: Double { minNorthing + Double(edge.metres) }

    /// True if `point` lies in this cell (west and south borders included).
    public func contains(_ point: PlanarPoint) -> Bool {
        point.projection == projection
            && (minEasting..<maxEasting).contains(point.easting)
            && (minNorthing..<maxNorthing).contains(point.northing)
    }

    /// The 8 cells around this one, in the same grid.
    public var neighbours: [Cell] {
        [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)].map { dc, dr in
            Cell(
                projection: projection, edge: edge, origin: origin,
                column: column + dc, row: row + dr)
        }
    }

    /// True if `other` is one of the 8 cells around this one. Cells of
    /// different grids (projection, edge or origin) are never neighbours, even
    /// if they touch on the map; comparing those is the cell-set query's job.
    public func isNeighbour(of other: Cell) -> Bool {
        projection == other.projection && edge == other.edge && origin == other.origin
            && other != self
            && abs(other.column - column) <= 1 && abs(other.row - row) <= 1
    }

    /// The centre of the cell as a WGS84 position.
    public func centre() throws(ProjectionError) -> GeoPoint {
        let half = Double(edge.metres) / 2
        return try Projector.unproject(
            PlanarPoint(
                easting: minEasting + half, northing: minNorthing + half, projection: projection))
    }

    /// The corners south-west, south-east, north-east, north-west as WGS84
    /// positions, for the cell polygon a client draws. Longitudes are wrapped
    /// to -180..<180, so a cell on the antimeridian has corners on both sides.
    public func corners() throws(ProjectionError) -> [GeoPoint] {
        var result: [GeoPoint] = []
        for (e, n) in [
            (minEasting, minNorthing), (maxEasting, minNorthing),
            (maxEasting, maxNorthing), (minEasting, maxNorthing),
        ] {
            result.append(
                try Projector.unproject(
                    PlanarPoint(easting: e, northing: n, projection: projection)))
        }
        return result
    }
}

// MARK: Cell ID

extension Cell {
    /// Stable text form, e.g. `g1:u33n:5000:4514:4054:-3:1170`: format version,
    /// projection, edge, east and north offset (metres), column, row. At most
    /// 44 ASCII characters, so it fits `RegionCellID` (64). The server can
    /// rebuild the cell from it for the cell-set query (step 22).
    public var id: String {
        let grid: String
        switch projection {
        case .lv95: grid = "lv95"
        case .utm(let zone, let hemisphere): grid = "u\(zone)\(hemisphere == .north ? "n" : "s")"
        }
        return [
            "g1", grid, "\(edge.metres)", "\(origin.eastMetres)", "\(origin.northMetres)",
            "\(column)", "\(row)",
        ].joined(separator: ":")
    }

    /// Parses `id`. Nil for anything `id` would not have produced.
    public init?(id: String) {
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 7, parts[0] == "g1",
            let projection = Self.projection(parts[1]),
            let edgeMetres = Self.integer(parts[2]),
            let edge = try? CellEdge(metres: edgeMetres),
            let east = Self.integer(parts[3]), (0..<edge.metres).contains(east),
            let north = Self.integer(parts[4]), (0..<edge.metres).contains(north),
            let column = Self.integer(parts[5]), abs(column) <= Self.maximumIndex,
            let row = Self.integer(parts[6]), abs(row) <= Self.maximumIndex
        else { return nil }
        self.init(
            projection: projection, edge: edge,
            origin: GridOrigin(eastMetres: east, northMetres: north), column: column, row: row)
    }

    /// Larger than any index `Grid.cell` can produce (100 000 km / 5 km).
    static let maximumIndex = 1_000_000

    private static func projection(_ text: Substring) -> Projection? {
        if text == "lv95" { return .lv95 }
        guard text.hasPrefix("u"), let last = text.last else { return nil }
        let hemisphere: Hemisphere
        switch last {
        case "n": hemisphere = .north
        case "s": hemisphere = .south
        default: return nil
        }
        guard let zone = integer(text.dropFirst().dropLast()), (1...60).contains(zone) else {
            return nil
        }
        return .utm(zone: zone, hemisphere: hemisphere)
    }

    /// Canonical decimal only: no sign "+", no leading zeros, no "-0", at most 9 digits.
    private static func integer(_ text: Substring) -> Int? {
        let digits = text.hasPrefix("-") ? text.dropFirst() : text
        guard !digits.isEmpty, digits.count <= 9, digits.allSatisfy({ ("0"..."9").contains($0) }),
            digits == "0" ? text == "0" : digits.first != "0"
        else { return nil }
        return Int(text)
    }
}
