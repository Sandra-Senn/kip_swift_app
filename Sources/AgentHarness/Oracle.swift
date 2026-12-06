import Foundation

/// What the reference oracle says about whether one agent should discover another.
enum DiscoveryVerdict: Sendable, Equatable {
    /// Must be discoverable: even the smallest effective reach and the worst-case
    /// cell geometry still reach the target. A correct server returns it.
    case discoverable
    /// Must not be discoverable: even the largest effective reach and the
    /// best-case cell geometry fall short. A correct server does not return it.
    case notDiscoverable
    /// The separation falls inside the reach jitter (±δ) or the cell-boundary
    /// uncertainty, so either answer is correct. The runner accepts both and
    /// leans on the metamorphic relations (monotonicity, determinism) instead.
    case ambiguous
}

/// An independent, deliberately simple reference implementation of the discovery
/// rule — the oracle the server's result is checked against (exposé Appendix H;
/// Barr et al., 2015, on the oracle problem).
///
/// It shares no code with `RegionKit.CellSetQuery`. It knows only the true
/// positions the harness assigned (never a server coordinate), its own
/// great-circle distance, and the public parameters c (cell edge), R (reach) and
/// δ (jitter bound). Because the server releases a *cell*, not the point, the
/// oracle folds in the worst-case cell geometry: a point can sit up to one full
/// cell diagonal (c·√2) from the near edge of its cell, for both the viewer and
/// the target. That turns an exact distance into a three-valued verdict a correct
/// server can never contradict:
///
/// - the cells contain the two points, so `gap ≤ d`; thus `d ≤ R·(1−δ)` ⇒ the
///   gap is within the smallest possible effective reach ⇒ **discoverable**;
/// - `gap ≥ d − 2·c·√2`, so `d − 2·c·√2 > R·(1+δ)` ⇒ the gap exceeds the largest
///   possible effective reach ⇒ **not discoverable**;
/// - otherwise **ambiguous**.
enum Oracle {
    /// Earth radius for the oracle's own haversine (mean radius, metres).
    static let earthRadiusMetres = 6_371_000.0

    /// Great-circle distance in metres between two WGS84 positions. The oracle's
    /// own geometry; it does not call into RegionKit.
    static func distanceMetres(
        latitude1: Double, longitude1: Double, latitude2: Double, longitude2: Double
    ) -> Double {
        let φ1 = latitude1 * .pi / 180
        let φ2 = latitude2 * .pi / 180
        let dφ = (latitude2 - latitude1) * .pi / 180
        let dλ = (longitude2 - longitude1) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * earthRadiusMetres * asin(min(1, h.squareRoot()))
    }

    /// The verdict for a true separation, a reach and a cell edge, with jitter
    /// bound δ (default 0.2, the server's `CellSetQuery.jitterBound`).
    static func verdict(
        distanceMetres distance: Double,
        reachMetres reach: Int,
        cellEdgeMetres cellEdge: Int,
        jitterBound: Double = 0.2
    ) -> DiscoveryVerdict {
        let lowestEffective = Double(reach) * (1 - jitterBound)
        let highestEffective = Double(reach) * (1 + jitterBound)
        let cellSlack = 2 * Double(cellEdge) * 2.0.squareRoot()

        if distance <= lowestEffective { return .discoverable }
        if distance - cellSlack > highestEffective { return .notDiscoverable }
        return .ambiguous
    }

    /// The verdict for two agents at their true (reported) positions.
    static func verdict(
        from a: SyntheticUser, to b: SyntheticUser,
        reachMetres reach: Int, cellEdgeMetres cellEdge: Int, jitterBound: Double = 0.2
    ) -> DiscoveryVerdict {
        verdict(
            distanceMetres: distanceMetres(
                latitude1: a.home.latitude, longitude1: a.home.longitude,
                latitude2: b.home.latitude, longitude2: b.home.longitude),
            reachMetres: reach, cellEdgeMetres: cellEdge, jitterBound: jitterBound)
    }
}
