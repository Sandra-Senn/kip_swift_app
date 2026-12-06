import Foundation

/// Request body for `PUT`/`DELETE /me/blocks`: the other user to block or
/// unblock. A path parameter is avoided on purpose, because blocking is
/// allowed against any user and would not fit the "resource routes answer
/// 403 to outsiders" rule the route-guard walk checks (step 16).
public struct BlockRequest: Hashable, Codable, Sendable {
    public var userID: UserID

    public init(userID: UserID) {
        self.userID = userID
    }
}

/// The users the signed-in user has blocked (`GET /me/blocks`). It lists
/// only the viewer's own blocks, never who blocked them: nobody learns that
/// they were blocked (exposé N1; a block is invisible to the blocked user).
public struct BlockList: Hashable, Codable, Sendable, AllowListedResponse {
    public var blocked: [UserID]

    public init(blocked: [UserID]) {
        self.blocked = blocked
    }

    public static let allowedFieldPaths: Set<String> = ["blocked[]"]
}

/// A reported chat message as a moderator sees it (`GET /admin/reports`).
/// Unlike `ChatMessage`, nothing is hidden: a moderator needs the body and
/// the author to act. Only moderators ever receive it (ModeratorMiddleware).
public struct ModeratedMessage: Hashable, Codable, Sendable, AllowListedResponse {
    public var id: ChatMessageID
    public var activityID: ActivityID
    public var authorID: UserID
    public var body: String
    public var sentAt: Date
    /// How many recipients reported it.
    public var reports: Int

    public init(
        id: ChatMessageID, activityID: ActivityID, authorID: UserID, body: String, sentAt: Date,
        reports: Int
    ) {
        self.id = id
        self.activityID = activityID
        self.authorID = authorID
        self.body = body
        self.sentAt = sentAt
        self.reports = reports
    }

    public static let allowedFieldPaths: Set<String> = [
        "id", "activityID", "authorID", "body", "sentAt", "reports",
    ]
}

/// The moderation queue: reported messages, most-reported first
/// (`GET /admin/reports`).
public struct ModerationQueue: Hashable, Codable, Sendable, AllowListedResponse {
    public var messages: [ModeratedMessage]

    public init(messages: [ModeratedMessage]) {
        self.messages = messages
    }

    public static let allowedFieldPaths: Set<String> =
        FieldAllowList.nest(ModeratedMessage.allowedFieldPaths, under: "messages[]")
}
