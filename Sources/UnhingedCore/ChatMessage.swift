import Foundation

/// Request body to post to an activity's group chat.
public struct NewChatMessage: Hashable, Codable, Sendable {
    public var body: String

    public init(body: String) {
        self.body = body
    }

    /// Returns a trimmed copy with "\n" line breaks, or throws.
    public func validated() throws(ValidationFailure) -> NewChatMessage {
        var check = Validator()
        let body = check.text(self.body, field: "body", length: Limits.chatMessage, multiline: true)
        try check.finish()
        return NewChatMessage(body: body)
    }
}

/// A message in an activity's group chat, visible to members only.
public struct ChatMessage: Hashable, Codable, Sendable, AllowListedResponse {
    public var id: ChatMessageID
    public var activityID: ActivityID
    public var authorID: UserID
    public var body: String
    public var sentAt: Date

    public init(
        id: ChatMessageID, activityID: ActivityID, authorID: UserID, body: String, sentAt: Date
    ) {
        self.id = id
        self.activityID = activityID
        self.authorID = authorID
        self.body = body
        self.sentAt = sentAt
    }

    public static let allowedFieldPaths: Set<String> = [
        "id", "activityID", "authorID", "body", "sentAt",
    ]
}
