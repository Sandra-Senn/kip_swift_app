import Foundation

@testable import UnhingedCore

/// Fully populated values: every optional set, every array non-empty, so
/// that encoding them shows every field the type can produce.
enum Samples {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let cell = RegionCellID("ch-5km-2600-1200")!

    static let skills = [
        ActivitySkill(kind: .canyoning, level: .advanced),
        ActivitySkill(kind: .freediving, level: .beginner),
        ActivitySkill(kind: .other, otherName: "Highlining", level: .intermediate),
    ]
    static let countries = [CountryCode("CH")!, CountryCode("IT")!]

    static let profile = Profile(
        userID: UserID(), displayName: "Alex", skills: skills, countries: countries,
        homeRegion: cell)

    static let user = User(id: profile.userID, profile: profile)

    static let meetingPoint = MeetingPoint(
        latitude: 46.6863, longitude: 7.8632, label: "Car park at the valley station")

    static let newActivity = NewActivity(
        kind: .canyoning, title: "Saxetbach canyoning", description: "Full day.\nWetsuits needed.",
        requiredLevel: .intermediate, startsAt: now.addingTimeInterval(86_400),
        meetingPoint: meetingPoint)

    static let summary = ActivitySummary(
        id: ActivityID(), kind: .other, otherName: "Highlining", title: "Highline at the gorge",
        description: "Full day.", requiredLevel: .intermediate,
        startsAt: now.addingTimeInterval(86_400), meetingPoint: meetingPoint, region: cell)

    static let detail = ActivityDetail(activity: summary, organiser: profile.publicView)
    static let release = RegionRelease(region: cell)
    static let activityList = ActivityList(activities: [summary])
    static let chatPage = ChatPage(messages: [message])
    static let blockList = BlockList(blocked: [UserID()])
    static let moderatedMessage = ModeratedMessage(
        id: ChatMessageID(), activityID: ActivityID(), authorID: UserID(), body: "flagged text",
        sentAt: now, reports: 2)
    static let moderationQueue = ModerationQueue(messages: [moderatedMessage])

    static let message = ChatMessage(
        id: ChatMessageID(), activityID: summary.id, authorID: profile.userID,
        body: "See you there", sentAt: now, flag: .possibleHarassment, yourDecision: .keep)

    static let session = AuthSession(
        token: "x7Qm-session-token", expiresAt: now.addingTimeInterval(30 * 86_400), user: user)

    /// One error of every reason, so the encoding shows every reason's keys.
    static let validationError = ValidationErrorResponse(
        ValidationFailure(errors: [
            FieldError("displayName", .tooShort(min: 1)),
            FieldError("displayName", .tooLong(max: 40)),
            FieldError("title", .invalidCharacters),
            FieldError("countries", .duplicate),
            FieldError("skills", .tooMany(max: 5)),
            FieldError("meetingPoint.latitude", .outOfRange),
            FieldError("startsAt", .notInFuture),
            FieldError("skills[0].otherName", .required),
            FieldError("skills[1].otherName", .notAllowed),
            FieldError("title", .restrictedContent),
        ]))

    static func encode(_ value: some Encodable) throws -> Data {
        try UnhingedJSON.makeEncoder().encode(value)
    }
}
