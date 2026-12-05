import Foundation

/// Request body to post to an activity's group chat.
public struct NewChatMessage: Hashable, Codable, Sendable, ContainsUserText {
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

    /// Chat messages are never refused by the filter, only flagged.
    public var userTexts: [UserText] {
        [UserText(field: "body", text: body, onMatch: .flagForRecipients)]
    }
}

/// Why the content filter flagged a chat message.
public enum MessageFlag: String, Codable, Hashable, Sendable, CaseIterable {
    case possibleHarassment = "possible_harassment"
}

/// What a recipient decided about a flagged message.
public enum FlagDecision: String, Codable, Hashable, Sendable, CaseIterable {
    /// The message is fine in this conversation; stop asking.
    case keep
    /// Report the message (and its author) to moderation.
    case report
}

/// Request body for a recipient's decision on a flagged message.
public struct FlaggedMessageReview: Hashable, Codable, Sendable {
    public var decision: FlagDecision

    public init(decision: FlagDecision) {
        self.decision = decision
    }
}

/// A message in an activity's group chat, visible to members only.
///
/// The server builds it per viewer:
/// - `flag` is set only for recipients. The author never learns that their
///   message was flagged.
/// - `yourDecision` is the viewer's own decision. Other members' decisions
///   are never shown, so nobody sees who reported a message.
public struct ChatMessage: Hashable, Codable, Sendable, AllowListedResponse {
    public var id: ChatMessageID
    public var activityID: ActivityID
    public var authorID: UserID
    public var body: String
    public var sentAt: Date
    public var flag: MessageFlag?
    public var yourDecision: FlagDecision?

    public init(
        id: ChatMessageID, activityID: ActivityID, authorID: UserID, body: String, sentAt: Date,
        flag: MessageFlag? = nil, yourDecision: FlagDecision? = nil
    ) {
        self.id = id
        self.activityID = activityID
        self.authorID = authorID
        self.body = body
        self.sentAt = sentAt
        self.flag = flag
        self.yourDecision = yourDecision
    }

    /// True if the app should ask the viewer "report or keep?".
    public var needsReview: Bool { flag != nil && yourDecision == nil }

    public static let allowedFieldPaths: Set<String> = [
        "id", "activityID", "authorID", "body", "sentAt", "flag", "yourDecision",
    ]
}

/// A page of an activity's group chat, oldest message first (step 29). The
/// client polls with the id of its last message to get the next page.
public struct ChatPage: Hashable, Codable, Sendable, AllowListedResponse {
    public var messages: [ChatMessage]

    public init(messages: [ChatMessage]) {
        self.messages = messages
    }

    public static let allowedFieldPaths: Set<String> =
        FieldAllowList.nest(ChatMessage.allowedFieldPaths, under: "messages[]")
}
