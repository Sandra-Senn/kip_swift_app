import Foundation

/// Request body for `PUT /me/position`, sent by the app when it opens or the
/// user's region changes, never as live tracking (exposé Appendix G, step 1).
///
/// The server uses the position once to compute the released region cell
/// and then forgets it: it is never stored, logged or returned.
public struct PositionUpdate: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Returns the position unchanged, or throws every problem found.
    public func validated() throws(ValidationFailure) -> PositionUpdate {
        var check = Validator()
        // NaN fails both range checks, so it is rejected too.
        if !(-90.0...90.0).contains(latitude) {
            check.add("latitude", .outOfRange)
        }
        if !(-180.0...180.0).contains(longitude) {
            check.add("longitude", .outOfRange)
        }
        try check.finish()
        return self
    }
}

/// Your released region cell, the answer to `PUT /me/position`. Only you
/// see it; others see an activity's region, never a person's.
public struct RegionRelease: Hashable, Codable, Sendable, AllowListedResponse {
    public var region: RegionCellID

    public init(region: RegionCellID) {
        self.region = region
    }

    public static let allowedFieldPaths: Set<String> = ["region"]
}

/// Activities found by `GET /activities?reach=…`, in a pseudo-random order
/// that says nothing about distance (exposé Appendix G, step 6).
public struct ActivityList: Hashable, Codable, Sendable, AllowListedResponse {
    public var activities: [ActivitySummary]

    public init(activities: [ActivitySummary]) {
        self.activities = activities
    }

    public static let allowedFieldPaths: Set<String> =
        FieldAllowList.nest(ActivitySummary.allowedFieldPaths, under: "activities[]")

    public static let allowedCoordinatePaths: Set<String> =
        FieldAllowList.nest(ActivitySummary.allowedCoordinatePaths, under: "activities[]")
}
