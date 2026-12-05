import Fluent
import Foundation
import UnhingedCore

// Database models. Enums are stored as their API raw values (text), so a new
// case needs no migration. Conversions to the UnhingedCore response types are
// at the bottom; responses are only ever built through them.
//
// No table stores a user's position. The only coordinates in the database
// are activity meeting points, which are places the organiser chose
// (checked by SchemaTests).

/// An account. The profile fields are nil until onboarding is finished.
final class UserModel: Model, @unchecked Sendable {
    static let schema = "users"

    @ID(key: .id) var id: UUID?
    @OptionalField(key: "display_name") var displayName: String?
    @Field(key: "countries") var countries: [String]
    /// The released region cell (Phase 3), never a position.
    @OptionalField(key: "home_cell") var homeCell: String?
    /// The epoch `homeCell` was drawn in. A cell from an older epoch is
    /// stale and replaced at the next position update.
    @OptionalField(key: "home_epoch") var homeEpoch: Int?
    /// A moderator may use the `/admin` routes (step 30). Set in the
    /// database, not through any API; false for every account by default.
    @Field(key: "is_moderator") var isModerator: Bool
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    @Children(for: \.$user) var skills: [UserSkillModel]

    init() {}

    init(id: UUID? = nil, displayName: String? = nil, countries: [String] = []) {
        self.id = id
        self.displayName = displayName
        self.countries = countries
        self.isModerator = false
    }
}

/// One activity on a user's profile.
final class UserSkillModel: Model, @unchecked Sendable {
    static let schema = "user_skills"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: UserModel
    @Field(key: "kind") var kind: String
    @OptionalField(key: "other_name") var otherName: String?
    @Field(key: "level") var level: String

    init() {}

    init(userID: UUID, skill: ActivitySkill) {
        self.$user.id = userID
        self.kind = skill.kind.rawValue
        self.otherName = skill.otherName
        self.level = skill.level.rawValue
    }
}

final class ActivityModel: Model, @unchecked Sendable {
    static let schema = "activities"

    @ID(key: .id) var id: UUID?
    @Parent(key: "organiser_id") var organiser: UserModel
    @Field(key: "kind") var kind: String
    @OptionalField(key: "other_name") var otherName: String?
    @Field(key: "title") var title: String
    @Field(key: "description") var description: String
    @Field(key: "required_level") var requiredLevel: String
    @Field(key: "starts_at") var startsAt: Date
    @Field(key: "meeting_latitude") var meetingLatitude: Double
    @Field(key: "meeting_longitude") var meetingLongitude: Double
    @Field(key: "meeting_label") var meetingLabel: String
    /// The organiser's released region cell when the activity was created.
    @Field(key: "region_cell") var regionCell: String
    /// Geohash of the centre of `regionCell` at `CellSetQuery.indexPrecision`,
    /// the index discover looks activities up by. Set by `POST /activities`;
    /// an activity without it is never discovered.
    @OptionalField(key: "region_geohash") var regionGeohash: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    // "meeting_location" (PostGIS geography) is computed by the database
    // from latitude and longitude and is only used in queries.

    init() {}

    /// `activity` must already be validated.
    init(id: UUID? = nil, organiserID: UUID, activity: NewActivity, regionCell: RegionCellID) {
        self.id = id
        self.$organiser.id = organiserID
        self.kind = activity.kind.rawValue
        self.otherName = activity.otherName
        self.title = activity.title
        self.description = activity.description
        self.requiredLevel = activity.requiredLevel.rawValue
        self.startsAt = activity.startsAt
        self.meetingLatitude = activity.meetingPoint.latitude
        self.meetingLongitude = activity.meetingPoint.longitude
        self.meetingLabel = activity.meetingPoint.label
        self.regionCell = regionCell.rawValue
    }
}

/// A user's membership in an activity, which grants access to its chat.
final class ActivityMemberModel: Model, @unchecked Sendable {
    static let schema = "activity_members"

    @ID(key: .id) var id: UUID?
    @Parent(key: "activity_id") var activity: ActivityModel
    @Parent(key: "user_id") var user: UserModel
    @Timestamp(key: "joined_at", on: .create) var joinedAt: Date?

    init() {}

    init(activityID: UUID, userID: UUID) {
        self.$activity.id = activityID
        self.$user.id = userID
    }
}

final class ChatMessageModel: Model, @unchecked Sendable {
    static let schema = "chat_messages"

    @ID(key: .id) var id: UUID?
    @Parent(key: "activity_id") var activity: ActivityModel
    @Parent(key: "author_id") var author: UserModel
    @Field(key: "body") var body: String
    /// Set by the content filter (ADR-0003); shown to recipients only.
    @OptionalField(key: "flag") var flag: String?
    @Timestamp(key: "sent_at", on: .create) var sentAt: Date?

    init() {}

    /// `message` must already be validated.
    init(activityID: UUID, authorID: UUID, message: NewChatMessage, flag: MessageFlag?) {
        self.$activity.id = activityID
        self.$author.id = authorID
        self.body = message.body
        self.flag = flag?.rawValue
    }
}

/// One recipient's decision on a flagged message (ADR-0003).
final class MessageReviewModel: Model, @unchecked Sendable {
    static let schema = "message_reviews"

    @ID(key: .id) var id: UUID?
    @Parent(key: "message_id") var message: ChatMessageModel
    @Parent(key: "reviewer_id") var reviewer: UserModel
    @Field(key: "decision") var decision: String
    @Timestamp(key: "decided_at", on: .create) var decidedAt: Date?

    init() {}

    init(messageID: UUID, reviewerID: UUID, decision: FlagDecision) {
        self.$message.id = messageID
        self.$reviewer.id = reviewerID
        self.decision = decision.rawValue
    }
}

// MARK: - Conversion to response types

/// A stored value that does not fit the API type, e.g. an unknown enum case.
struct StoredValueError: Error, CustomStringConvertible {
    let table: String
    let column: String
    let value: String

    var description: String { "Invalid stored value in \(table).\(column): \(value)" }
}

private func decode<T: RawRepresentable<String>>(
    _ type: T.Type, _ value: String, table: String, column: String
) throws -> T {
    guard let decoded = T(rawValue: value) else {
        throw StoredValueError(table: table, column: column, value: value)
    }
    return decoded
}

extension UserSkillModel {
    func dto() throws -> ActivitySkill {
        ActivitySkill(
            kind: try decode(ActivityKind.self, kind, table: Self.schema, column: "kind"),
            otherName: otherName,
            level: try decode(ExperienceLevel.self, level, table: Self.schema, column: "level"))
    }
}

extension UserModel {
    /// The owner's view of the profile, or nil before onboarding.
    func profile(skills: [UserSkillModel]) throws -> Profile? {
        guard let displayName else { return nil }
        return Profile(
            userID: UserID(try requireID()),
            displayName: displayName,
            skills: try skills.map { try $0.dto() },
            countries: try countries.map { code in
                guard let country = CountryCode(code) else {
                    throw StoredValueError(table: Self.schema, column: "countries", value: code)
                }
                return country
            },
            homeRegion: try homeCell.map { cell in
                guard let region = RegionCellID(cell) else {
                    throw StoredValueError(table: Self.schema, column: "home_cell", value: cell)
                }
                return region
            })
    }
}

extension ActivityModel {
    func summary() throws -> ActivitySummary {
        guard let region = RegionCellID(regionCell) else {
            throw StoredValueError(table: Self.schema, column: "region_cell", value: regionCell)
        }
        return ActivitySummary(
            id: ActivityID(try requireID()),
            kind: try decode(ActivityKind.self, kind, table: Self.schema, column: "kind"),
            otherName: otherName,
            title: title,
            description: description,
            requiredLevel: try decode(
                ExperienceLevel.self, requiredLevel, table: Self.schema, column: "required_level"),
            startsAt: startsAt,
            meetingPoint: MeetingPoint(
                latitude: meetingLatitude, longitude: meetingLongitude, label: meetingLabel),
            region: region)
    }
}

extension ChatMessageModel {
    /// The message as `viewer` sees it. The flag is shown to recipients
    /// only, never to the author (ADR-0003); `decision` is the viewer's own.
    func dto(for viewer: UserID, decision: FlagDecision?) throws -> ChatMessage {
        guard let sentAt else {
            throw StoredValueError(table: Self.schema, column: "sent_at", value: "null")
        }
        let authorID = UserID($author.id)
        let isAuthor = viewer == authorID
        return ChatMessage(
            id: ChatMessageID(try requireID()),
            activityID: ActivityID($activity.id),
            authorID: authorID,
            body: body,
            sentAt: sentAt,
            flag: isAuthor
                ? nil
                : try flag.map {
                    try decode(MessageFlag.self, $0, table: Self.schema, column: "flag")
                },
            yourDecision: isAuthor ? nil : decision)
    }
}

/// One user blocking another (step 30). The effect is symmetric: if either
/// of a pair blocked the other, they are invisible to each other and cannot
/// join or chat (exposé N1). The row records only who did the blocking, so a
/// moderator could tell the two apart; the blocked user is never told.
final class BlockModel: Model, @unchecked Sendable {
    static let schema = "blocks"

    @ID(key: .id) var id: UUID?
    @Parent(key: "blocker_id") var blocker: UserModel
    @Parent(key: "blocked_id") var blocked: UserModel
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(blockerID: UUID, blockedID: UUID) {
        self.$blocker.id = blockerID
        self.$blocked.id = blockedID
    }
}
