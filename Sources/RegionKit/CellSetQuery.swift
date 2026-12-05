import Crypto
import Foundation

/// The reach R a viewer chose with the slider, in whole metres,
/// c_min ≤ R ≤ 100 km (exposé Appendix G, parameters).
public struct Reach: Sendable, Hashable {
    public static let minimumMetres = CellEdge.minimum.metres
    public static let maximumMetres = 100_000

    public let metres: Int

    public init(metres: Int) throws(CellSetQueryError) {
        guard (Self.minimumMetres...Self.maximumMetres).contains(metres) else {
            throw .reachOutOfRange
        }
        self.metres = metres
    }
}

public enum CellSetQueryError: Error, Equatable {
    /// The reach is below c_min or above 100 km.
    case reachOutOfRange
    /// The reach is below the viewer's own cell edge: the filter would be
    /// finer than the cloak.
    case reachBelowCellEdge
}

/// The reach slider as a cell-set query (exposé Appendix G, steps 5 and 6).
///
/// A target cell is in the set when the gap between it and the viewer's
/// cell, the shortest distance between the two squares, is at most
/// R_eff = R·(1 + η). η ∈ [−δ, δ] comes from HMAC(K, viewer ‖ target ‖ epoch),
/// so it is the same every time the viewer asks about that target in the
/// epoch and cannot be averaged out, while the exact threshold stays unknown.
///
/// Cells are compared by position, never by index, so cells of different
/// grids, projections or UTM zones work, including across the antimeridian.
/// Only cells go in, only "in or out" comes out: no distance, and the order of
/// results is pseudo-random (`ordered`), never by distance.
public struct CellSetQuery: Sendable {
    /// δ: the jitter of the reach, ±20 % (exposé Appendix G). Fixed in ADR-0002.
    public static let jitterBound = 0.2
    /// Geohash precision of the index column for released cells
    /// (39 × 20 km at the equator), so a 100 km query needs few candidates.
    public static let indexPrecision = 4

    let key: GridKey
    let viewer: UUID
    let cell: Cell
    let reach: Reach
    let epoch: Int

    /// `cell` is the viewer's released cell, `epoch` the current epoch. The
    /// reach must not be below the viewer's cell edge.
    public init(key: GridKey, viewer: UUID, cell: Cell, reach: Reach, epoch: Int)
        throws(CellSetQueryError)
    {
        guard reach.metres >= cell.edge.metres else { throw .reachBelowCellEdge }
        self.key = key
        self.viewer = viewer
        self.cell = cell
        self.reach = reach
        self.epoch = epoch
    }

    /// True if `target`, the released cell of the user `organiser`, is in the
    /// set. η is per organiser, not per activity, so several activities of
    /// one organiser do not give several thresholds to compare.
    public func includes(_ target: Cell, organiser: UUID) throws -> Bool {
        let effective =
            Double(reach.metres)
            * (1 + Self.jitter(key: key, viewer: viewer, target: organiser, epoch: epoch))
        // Cheap bound first: far cells are out without any projection.
        let centres = try Self.sphericalDistance(cell.centre(), target.centre())
        let halfDiagonals =
            (Double(cell.edge.metres) + Double(target.edge.metres)) * 0.5.squareRoot()
        if centres - halfDiagonals * Self.scaleTolerance > effective { return false }
        return try Self.gap(cell, target) <= effective
    }

    /// Geohashes to look up released cells in the index, at
    /// `indexPrecision` or coarser near the poles: an index value is a
    /// candidate when it starts with one of them. They cover every cell that
    /// `includes` can accept, for any target cell edge; filter the candidates
    /// with `includes` afterwards.
    public func candidateGeohashes() throws -> Set<Geohash> {
        let largestHalfDiagonal =
            (Double(cell.edge.metres) + Double(CellEdge.maximum.metres)) * 0.5.squareRoot()
        let radius =
            (Double(reach.metres) * (1 + Self.jitterBound) + largestHalfDiagonal)
            * Self.scaleTolerance
        var precision = Self.indexPrecision
        while true {
            do {
                return try Geohash.covering(
                    around: cell, radiusMetres: radius, precision: precision)
            } catch GeohashError.tooManyCells where precision > 1 {
                precision -= 1
            }
        }
    }

    /// `items` in a stable pseudo-random order for this viewer and epoch,
    /// by HMAC(K, viewer ‖ id ‖ epoch). Repeating the query gives the same
    /// order; it reveals nothing about distance.
    public func ordered<T>(_ items: [T], id: (T) -> UUID) -> [T] {
        items
            .map {
                (rank: Self.mac(key, .resultOrder, viewer, id($0), epoch), item: $0)
            }
            .sorted { $0.rank.lexicographicallyPrecedes($1.rank) }
            .map(\.item)
    }

    // MARK: Jitter

    /// η ∈ [−δ, δ] for one viewer, target and epoch: the first 8 bytes of
    /// HMAC-SHA256(K, "unhinged.reach-jitter.v1" ‖ 0x00 ‖ viewer ‖ target ‖
    /// epoch), mapped uniformly. The label keeps this use of K apart from the
    /// grid origin and the result order.
    static func jitter(key: GridKey, viewer: UUID, target: UUID, epoch: Int) -> Double {
        let bytes = mac(key, .reachJitter, viewer, target, epoch)
        let word = bytes[0..<8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let unit = Double(word >> 11) / Double(1 << 53)  // uniform in [0, 1)
        return jitterBound * (2 * unit - 1)
    }

    /// What K is used for here. Each use has its own label, so the uses are
    /// independent of each other and of the grid origin.
    enum Purpose: String {
        case reachJitter = "unhinged.reach-jitter.v1"
        case resultOrder = "unhinged.result-order.v1"
    }

    /// HMAC-SHA256(K, label of `purpose` ‖ 0x00 ‖ a (16 bytes) ‖ b (16 bytes) ‖ epoch (Int64,
    /// big-endian)). All parts after the label have a fixed length.
    static func mac(_ key: GridKey, _ purpose: Purpose, _ a: UUID, _ b: UUID, _ epoch: Int)
        -> [UInt8]
    {
        var message = Data(purpose.rawValue.utf8)
        message.append(0)
        withUnsafeBytes(of: a.uuid) { message.append(contentsOf: $0) }
        withUnsafeBytes(of: b.uuid) { message.append(contentsOf: $0) }
        withUnsafeBytes(of: Int64(epoch).bigEndian) { message.append(contentsOf: $0) }
        return Array(HMAC<SHA256>.authenticationCode(for: message, using: key.key))
    }

    // MARK: Geometry

    /// Allowance for the scale of a transverse Mercator plane away from its
    /// central meridian (below 0.5 % within 700 km of it).
    static let scaleTolerance = 1.01

    /// Great-circle distance in metres between two positions.
    static func sphericalDistance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let φ1 = a.latitude * .pi / 180, φ2 = b.latitude * .pi / 180
        let dφ = φ2 - φ1
        let dλ = Projector.wrapLongitude(b.longitude - a.longitude) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * Geohash.earthRadiusMetres * asin(min(1, h.squareRoot()))
    }

    /// The shortest distance in metres between two cells, 0 if they touch or
    /// overlap. Both are drawn in the UTM zone of the first cell's centre,
    /// which works for any projection and across the antimeridian.
    static func gap(_ a: Cell, _ b: Cell) throws -> Double {
        let plane = try Projector.utm(for: a.centre())
        let first = try a.corners().map { try Projector.project($0, using: plane) }
        let second = try b.corners().map { try Projector.project($0, using: plane) }
        return quadrilateralGap(first, second)
    }

    /// Shortest distance between two convex polygons (corners in the same
    /// order, here counter-clockwise), 0 if they intersect.
    static func quadrilateralGap(_ a: [PlanarPoint], _ b: [PlanarPoint]) -> Double {
        if a.contains(where: { isInside($0, b) }) || b.contains(where: { isInside($0, a) }) {
            return 0
        }
        var shortest = Double.infinity
        for i in a.indices {
            for j in b.indices {
                shortest = min(
                    shortest,
                    segmentDistance(
                        a[i], a[(i + 1) % a.count], b[j], b[(j + 1) % b.count]))
            }
        }
        return shortest
    }

    private static func cross(_ o: PlanarPoint, _ a: PlanarPoint, _ b: PlanarPoint) -> Double {
        (a.easting - o.easting) * (b.northing - o.northing)
            - (a.northing - o.northing) * (b.easting - o.easting)
    }

    /// True if `p` lies in the convex polygon `polygon` (borders included),
    /// whichever way its corners turn.
    private static func isInside(_ p: PlanarPoint, _ polygon: [PlanarPoint]) -> Bool {
        let signs = polygon.indices.map {
            cross(polygon[$0], polygon[($0 + 1) % polygon.count], p)
        }
        return signs.allSatisfy { $0 >= 0 } || signs.allSatisfy { $0 <= 0 }
    }

    private static func pointSegmentDistance(
        _ p: PlanarPoint, _ a: PlanarPoint, _ b: PlanarPoint
    ) -> Double {
        let dx = b.easting - a.easting, dy = b.northing - a.northing
        let lengthSquared = dx * dx + dy * dy
        var t = 0.0
        if lengthSquared > 0 {
            t = ((p.easting - a.easting) * dx + (p.northing - a.northing) * dy) / lengthSquared
            t = min(1, max(0, t))
        }
        let ex = a.easting + t * dx - p.easting, ey = a.northing + t * dy - p.northing
        return (ex * ex + ey * ey).squareRoot()
    }

    private static func segmentDistance(
        _ a1: PlanarPoint, _ a2: PlanarPoint, _ b1: PlanarPoint, _ b2: PlanarPoint
    ) -> Double {
        let d1 = cross(a1, a2, b1), d2 = cross(a1, a2, b2)
        let d3 = cross(b1, b2, a1), d4 = cross(b1, b2, a2)
        if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
        {
            return 0
        }
        return min(
            pointSegmentDistance(a1, b1, b2), pointSegmentDistance(a2, b1, b2),
            pointSegmentDistance(b1, a1, a2), pointSegmentDistance(b2, a1, a2))
    }
}
