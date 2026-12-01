import Foundation

/// Where an activity starts: a place the organiser pins on the map, never
/// a GPS position (exposé: "meeting points are places, not people").
public struct MeetingPoint: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Short description, e.g. "Car park at the valley station".
    public var label: String

    public init(latitude: Double, longitude: Double, label: String) {
        self.latitude = latitude
        self.longitude = longitude
        self.label = label
    }
}

/// Request body to create an activity.
public struct NewActivity: Hashable, Codable, Sendable, ContainsUserText {
    public var kind: ActivityKind
    /// Free-text name, only for `kind == .other`.
    public var otherName: String?
    public var title: String
    public var description: String
    public var requiredLevel: ExperienceLevel
    public var startsAt: Date
    public var meetingPoint: MeetingPoint

    public init(
        kind: ActivityKind, otherName: String? = nil, title: String, description: String,
        requiredLevel: ExperienceLevel, startsAt: Date, meetingPoint: MeetingPoint
    ) {
        self.kind = kind
        self.otherName = otherName
        self.title = title
        self.description = description
        self.requiredLevel = requiredLevel
        self.startsAt = startsAt
        self.meetingPoint = meetingPoint
    }

    /// Returns a trimmed copy, or throws every problem found.
    ///
    /// Only format is checked here. The restricted-term filter (Phase 4)
    /// runs on the server in addition.
    public func validated(now: Date) throws(ValidationFailure) -> NewActivity {
        var check = Validator()
        let otherName = check.otherName(self.otherName, kind: kind, field: "otherName")
        let title = check.text(self.title, field: "title", length: Limits.activityTitle)
        let description = check.text(
            self.description, field: "description", length: Limits.activityDescription,
            multiline: true)
        let label = check.text(
            meetingPoint.label, field: "meetingPoint.label", length: Limits.meetingPointLabel)

        // NaN fails both range checks, so it is rejected too.
        if !(-90.0...90.0).contains(meetingPoint.latitude) {
            check.add("meetingPoint.latitude", .outOfRange)
        }
        if !(-180.0...180.0).contains(meetingPoint.longitude) {
            check.add("meetingPoint.longitude", .outOfRange)
        }
        if startsAt <= now {
            check.add("startsAt", .notInFuture)
        }

        try check.finish()
        var copy = self
        copy.otherName = otherName
        copy.title = title
        copy.description = description
        copy.meetingPoint.label = label
        return copy
    }

    public var userTexts: [UserText] {
        var texts = [
            UserText(field: "title", text: title),
            UserText(field: "description", text: description),
            UserText(field: "meetingPoint.label", text: meetingPoint.label),
        ]
        if let otherName {
            texts.append(UserText(field: "otherName", text: otherName))
        }
        return texts
    }
}

/// An activity as anyone who discovers it sees it, including the meeting
/// point pin on the map.
///
/// The meeting point is a place the organiser chose, never a user's
/// position. The organiser is not included: who runs an activity is shown
/// only to members, so pins cannot be used to follow a person.
public struct ActivitySummary: Hashable, Codable, Sendable, AllowListedResponse {
    public var id: ActivityID
    public var kind: ActivityKind
    public var otherName: String?
    public var title: String
    public var description: String
    public var requiredLevel: ExperienceLevel
    public var startsAt: Date
    public var meetingPoint: MeetingPoint
    public var region: RegionCellID

    public init(
        id: ActivityID, kind: ActivityKind, otherName: String? = nil, title: String,
        description: String, requiredLevel: ExperienceLevel, startsAt: Date,
        meetingPoint: MeetingPoint, region: RegionCellID
    ) {
        self.id = id
        self.kind = kind
        self.otherName = otherName
        self.title = title
        self.description = description
        self.requiredLevel = requiredLevel
        self.startsAt = startsAt
        self.meetingPoint = meetingPoint
        self.region = region
    }

    public static let allowedFieldPaths: Set<String> = [
        "id", "kind", "otherName", "title", "description", "requiredLevel", "startsAt",
        "meetingPoint.latitude", "meetingPoint.longitude", "meetingPoint.label", "region",
    ]

    public static let allowedCoordinatePaths: Set<String> = [
        "meetingPoint.latitude", "meetingPoint.longitude",
    ]
}

/// An activity as its members see it: adds the organiser.
///
/// The server may return it only to members (authorization, step 14).
public struct ActivityDetail: Hashable, Codable, Sendable, AllowListedResponse {
    public var activity: ActivitySummary
    public var organiser: PublicProfile

    public init(activity: ActivitySummary, organiser: PublicProfile) {
        self.activity = activity
        self.organiser = organiser
    }

    public static let allowedFieldPaths: Set<String> =
        FieldAllowList.nest(ActivitySummary.allowedFieldPaths, under: "activity")
        .union(FieldAllowList.nest(PublicProfile.allowedFieldPaths, under: "organiser"))

    public static let allowedCoordinatePaths: Set<String> =
        FieldAllowList.nest(ActivitySummary.allowedCoordinatePaths, under: "activity")
}
