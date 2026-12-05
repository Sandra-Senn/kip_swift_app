import Fluent
import UnhingedCore
import Vapor

/// An activity's group chat, members only (step 29; exposé MVP 3 and
/// ADR-0003). Every route is behind `ActivityAccessMiddleware(role: .member)`,
/// so leaving the activity ends chat access at once (P3) and a non-member
/// gets 403, also for an activity they could otherwise discover (N5/IDOR).
///
/// - `GET /activities/:activityID/messages?after=<messageID>` → `ChatPage`:
///   the chat in order, the oldest first. `after` is the id of the last
///   message the client already has; omit it for the first page. Polling,
///   not WebSocket (a stretch goal). At most `pageSize` messages per call.
/// - `POST /activities/:activityID/messages` with `NewChatMessage` →
///   `ChatMessage`: post a message. The content filter scans it and, on a
///   match, stores the `possible_harassment` flag; the message is never
///   refused (ADR-0003). The author's own view never shows the flag.
/// - `POST /activities/:activityID/messages/:messageID/review` with
///   `FlaggedMessageReview` → `ChatMessage`: a recipient keeps or reports a
///   flagged message. The author cannot review their own message (403), nor
///   can anyone review a message from another activity (403).
struct ChatController: RouteCollection {
    /// Most messages returned by one poll. A client that is further behind
    /// pages forward with `after`.
    static let pageSize = 200

    func boot(routes: any RoutesBuilder) throws {
        let chat = routes.grouped("activities")
            .grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
            .grouped(":\(ActivityAccessMiddleware.parameter)")
            .grouped(ActivityAccessMiddleware(role: .member))

        chat.get("messages", use: list)
        chat.post("messages", use: post)
        chat.post("messages", ":messageID", "review", use: review)
    }

    // MARK: List

    @Sendable
    func list(request: Request) async throws -> ChatPage {
        let viewer = try request.user.id
        try await Blocks.requireNotBlocked(
            viewer.rawValue, fromOrganiserOf: try request.activity, on: request.db)
        let activityID = try request.activity.requireID()

        var query = ChatMessageModel.query(on: request.db)
            .filter(\.$activity.$id == activityID)
            .sort(\.$sentAt, .ascending)
            .sort(\.$id, .ascending)
            .limit(Self.pageSize)

        // `after` is the client's last message id; return what comes after it.
        if let raw = request.query[String.self, at: "after"] {
            guard let afterID = UUID(uuidString: raw),
                let cursor = try await ChatMessageModel.query(on: request.db)
                    .filter(\.$activity.$id == activityID)
                    .filter(\.$id == afterID)
                    .first(),
                let cursorSentAt = cursor.sentAt
            else {
                throw ValidationFailure(errors: [FieldError("after", .invalidCharacters)])
            }
            query = query.group(.or) { outer in
                outer.filter(\.$sentAt > cursorSentAt)
                outer.group(.and) { tie in
                    tie.filter(\.$sentAt == cursorSentAt).filter(\.$id > afterID)
                }
            }
        }

        let messages = try await query.all()
        let decisions = try await decisions(of: viewer, for: messages, on: request.db)
        return ChatPage(
            messages: try messages.map {
                try $0.dto(for: viewer, decision: decisions[try $0.requireID()])
            })
    }

    // MARK: Post

    @Sendable
    func post(request: Request) async throws -> ChatMessage {
        let author = try request.user.id
        try await Blocks.requireNotBlocked(
            author.rawValue, fromOrganiserOf: try request.activity, on: request.db)
        let message = try request.content.decode(NewChatMessage.self).validated()
        let flag = request.application.contentFilter.chatFlag(for: message)
        let activityID = try request.activity.requireID()

        let model = ChatMessageModel(
            activityID: activityID, authorID: author.rawValue, message: message, flag: flag)
        try await model.create(on: request.db)
        // The author's own view: no flag, no decision (ADR-0003).
        return try model.dto(for: author, decision: nil)
    }

    // MARK: Review

    @Sendable
    func review(request: Request) async throws -> ChatMessage {
        let reviewer = try request.user.id
        try await Blocks.requireNotBlocked(
            reviewer.rawValue, fromOrganiserOf: try request.activity, on: request.db)
        let decision = try request.content.decode(FlaggedMessageReview.self).decision
        let message = try await ActivityAccess.messageToReview(
            try request.parameters.require("messageID", as: UUID.self),
            in: try request.activity, by: reviewer.rawValue, on: request.db)
        let messageID = try message.requireID()

        // One decision per recipient and message; a changed mind replaces it.
        if let existing = try await MessageReviewModel.query(on: request.db)
            .filter(\.$message.$id == messageID)
            .filter(\.$reviewer.$id == reviewer.rawValue)
            .first()
        {
            existing.decision = decision.rawValue
            try await existing.save(on: request.db)
        } else {
            try await MessageReviewModel(
                messageID: messageID, reviewerID: reviewer.rawValue, decision: decision
            ).create(on: request.db)
        }
        return try message.dto(for: reviewer, decision: decision)
    }

    // MARK: Helpers

    /// The reviewer's own decision per message id, for the messages in a page.
    private func decisions(
        of reviewer: UserID, for messages: [ChatMessageModel], on db: any Database
    ) async throws -> [UUID: FlagDecision] {
        let ids = try messages.map { try $0.requireID() }
        guard !ids.isEmpty else { return [:] }
        let rows = try await MessageReviewModel.query(on: db)
            .filter(\.$reviewer.$id == reviewer.rawValue)
            .filter(\.$message.$id ~~ ids)
            .all()
        var byMessage: [UUID: FlagDecision] = [:]
        for row in rows where FlagDecision(rawValue: row.decision) != nil {
            byMessage[row.$message.id] = FlagDecision(rawValue: row.decision)
        }
        return byMessage
    }
}

extension ChatMessage: Content {}
extension ChatPage: Content {}
