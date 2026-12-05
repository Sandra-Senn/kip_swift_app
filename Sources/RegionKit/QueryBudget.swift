import Foundation

/// The answer to one query against a `QueryBudget`.
public enum BudgetDecision: Sendable, Equatable {
    /// The query counts and may run; `remaining` more fit in the window.
    case allowed(remaining: Int)
    /// Refused (HTTP 429). Retry after this many seconds, when the oldest
    /// counted query leaves the window. A refused query does not count.
    case exhausted(retryAfter: TimeInterval)
}

/// A sliding-window budget of region queries per key, e.g. per account
/// (exposé Appendix G step 6, attack A4). It makes trilateration and Sybil
/// probing expensive: about 30 queries per hour, proposal for ADR-0002.
///
/// The window slides, so there is no burst of twice the limit around a
/// fixed hour border. Only timestamps are kept, never positions, and a key is
/// dropped once all its queries left the window. State is in memory: it is
/// per process and starts empty after a restart.
public actor QueryBudget<Key: Hashable & Sendable> {
    public static var defaultLimit: Int { 30 }
    public static var defaultWindow: TimeInterval { 3_600 }

    public nonisolated let limit: Int
    public nonisolated let window: TimeInterval
    private var spent: [Key: [Date]] = [:]
    private var lastPrune = Date.distantPast

    public init(limit: Int = defaultLimit, window: TimeInterval = defaultWindow) {
        precondition(limit > 0 && window > 0, "a budget needs a positive limit and window")
        self.limit = limit
        self.window = window
    }

    /// Counts one query of `key` at `now` if the budget allows it.
    public func spend(_ key: Key, at now: Date) -> BudgetDecision {
        pruneIfDue(now)
        let start = now.addingTimeInterval(-window)
        var times = (spent[key] ?? []).filter { $0 > start }
        guard times.count < limit else {
            spent[key] = times
            let wait = times.min()!.addingTimeInterval(window).timeIntervalSince(now)
            // A clock that went backwards must not stretch the wait beyond one window.
            return .exhausted(retryAfter: min(window, wait))
        }
        times.append(now)
        spent[key] = times
        return .allowed(remaining: limit - times.count)
    }

    /// Number of keys with queries still in the window (for tests).
    var trackedKeys: Int { spent.count }

    /// At most once per window, drops every key whose queries all left it.
    private func pruneIfDue(_ now: Date) {
        guard now.timeIntervalSince(lastPrune) >= window else { return }
        lastPrune = now
        let start = now.addingTimeInterval(-window)
        spent = spent.filter { $0.value.contains { $0 > start } }
    }
}

/// When and where a user last reported a position. Only the released cell
/// is known, never the position itself.
public struct PositionReport: Sendable, Equatable {
    public let cell: Cell
    public let at: Date

    public init(cell: Cell, at: Date) {
        self.cell = cell
        self.at = at
    }
}

/// Flags implausible position jumps (exposé Appendix G step 6, attack A4):
/// a user who reports a position farther from the previous one than any
/// airliner could have flown in the time between is probably spoofing GPS.
/// The caller decides what follows, e.g. keep the previous release.
public enum PositionPlausibility {
    /// Faster than an airliner. Proposal for ADR-0002.
    public static let maximumSpeedMetresPerSecond = 1_000_000.0 / 3_600

    /// True unless reaching `position` at `date` from the previous report
    /// needs more than the maximum speed. The previous position is known only
    /// to lie near its cell, so the distance is measured from the cell centre
    /// minus the movement threshold of the sticky release: anywhere within it
    /// is never a jump. A report dated before the previous one counts as no
    /// time passed.
    public static func isPlausible(
        _ position: GeoPoint, at date: Date, after previous: PositionReport
    ) -> Bool {
        guard let centre = try? previous.cell.centre() else { return false }
        let allowance = StickyRelease.movementThreshold * Double(previous.cell.edge.metres)
        let travelled = max(0, sphericalDistance(position, centre) - allowance)
        let seconds = max(0, date.timeIntervalSince(previous.at))
        return travelled <= maximumSpeedMetresPerSecond * seconds
    }

    /// Great-circle distance in metres.
    static func sphericalDistance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let φ1 = a.latitude * .pi / 180, φ2 = b.latitude * .pi / 180
        let dφ = φ2 - φ1
        let dλ = Projector.wrapLongitude(b.longitude - a.longitude) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * Geohash.earthRadiusMetres * asin(min(1, h.squareRoot()))
    }
}
