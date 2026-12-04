import Foundation

/// The 7-day period after which every user gets a new grid and a new draw
/// (exposé Appendix G, step 4). Epochs count from the Unix epoch in UTC.
public enum Epoch {
    public static let length: TimeInterval = 7 * 24 * 60 * 60

    public static func index(of date: Date) -> Int {
        Int((date.timeIntervalSince1970 / length).rounded(.down))
    }
}

/// What is kept about a user's location: the released cell and the epoch it
/// was drawn in. It holds no coordinate.
public struct Release: Sendable, Hashable {
    public let cell: Cell
    public let epoch: Int

    public init(cell: Cell, epoch: Int) {
        self.cell = cell
        self.epoch = epoch
    }
}

/// Sticky release (exposé Appendix G, steps 2–4): add planar Laplace noise
/// to the position, snap it to the user's grid for the epoch, and keep only
/// the cell. A new draw happens only in a new epoch, for a new cell edge, or
/// after the user moved away from the released cell; otherwise the previous
/// release is returned unchanged, so repeated requests cannot average the
/// noise out. The position itself is never kept.
public struct StickyRelease: Sendable {
    /// A user counts as moved when the position is more than this many cell
    /// edges from the centre of the released cell. Only the cell is stored,
    /// so movement is measured from its centre; noise alone puts the true
    /// position up to about 1.2 c from it (r₉₀ = c/2 plus half a diagonal).
    /// At 2 c a stationary user redraws with probability below 0.1 %.
    /// Proposal; fixed in ADR-0002.
    public static let movementThreshold = 2.0

    let key: GridKey

    public init(key: GridKey) {
        self.key = key
        #if TESTING
            controlPlane = nil
        #endif
    }

    /// The release for `position`, reusing `previous` if it still applies.
    public func release(
        _ position: GeoPoint, user: UUID, edge: CellEdge, previous: Release?
    ) throws(ProjectionError) -> Release {
        let epoch = Epoch.index(of: now())
        if let previous, previous.epoch == epoch, previous.cell.edge == edge,
            Self.isNear(position, previous.cell)
        {
            return previous
        }
        var rng = generator()
        let origin = GridOrigin.derive(key: key, user: user, epoch: epoch, edge: edge)
        let noisy = PlanarLaplace(cellEdge: edge).perturb(
            try Projector.project(position), using: &rng)
        return Release(
            cell: try Grid.cell(containing: noisy, edge: edge, origin: origin), epoch: epoch)
    }

    /// True if `position` is within the movement threshold of the centre of
    /// `cell`, measured in the cell's projection.
    static func isNear(_ position: GeoPoint, _ cell: Cell) -> Bool {
        guard let here = try? Projector.project(position, using: cell.projection) else {
            return false
        }
        let size = Double(cell.edge.metres)
        let dx = here.easting - (cell.minEasting + size / 2)
        let dy = here.northing - (cell.minNorthing + size / 2)
        return (dx * dx + dy * dy).squareRoot() <= movementThreshold * size
    }

    private func now() -> Date {
        #if TESTING
            if let controlPlane { return controlPlane.now() }
        #endif
        return Date()
    }

    private func generator() -> AnyGenerator {
        #if TESTING
            if let controlPlane { return AnyGenerator(base: controlPlane.makeGenerator()) }
        #endif
        return AnyGenerator(base: SystemRandomNumberGenerator())
    }

    #if TESTING
        let controlPlane: (any TestControlPlane)?

        /// Fixed clock and seeded noise, for tests and the agent harness only.
        public init(key: GridKey, controlPlane: any TestControlPlane) {
            self.key = key
            self.controlPlane = controlPlane
        }
    #endif
}

struct AnyGenerator: RandomNumberGenerator {
    var base: any RandomNumberGenerator
    mutating func next() -> UInt64 { base.next() }
}

#if TESTING
    /// Injectable clock and random source. Exists only in debug builds; the
    /// release check fails if this name reaches a release binary (rule 1).
    public protocol TestControlPlane: Sendable {
        func now() -> Date
        func makeGenerator() -> any RandomNumberGenerator
    }
#endif
