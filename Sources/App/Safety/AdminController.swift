import Fluent
import UnhingedCore
import Vapor

/// Requires the signed-in user to be a moderator; otherwise 403 (step 30).
/// Put it behind `SessionAuthenticator` and `AuthenticatedUser.guardMiddleware()`,
/// so an anonymous request is 401 and a signed-in non-moderator is 403.
///
/// The moderator flag is set in the database, never through the API.
struct ModeratorMiddleware: AsyncMiddleware {
    func respond(
        to request: Request, chainingTo next: any AsyncResponder
    ) async throws -> Response {
        let userID = try request.user.id.rawValue
        guard let user = try await UserModel.find(userID, on: request.db), user.isModerator else {
            throw Abort(.forbidden)
        }
        return try await next.respond(to: request)
    }
}

/// Moderator-only review and removal of reported content (step 30; exposé
/// "report and removal flow", risk R12/R13).
///
/// A report is a recipient's `report` decision on a flagged chat message
/// (step 29); each such decision is a moderation entry. A moderator reads the
/// queue and removes the content.
///
/// - `GET /admin/reports` → `ModerationQueue`: reported messages, most
///   reports first.
/// - `DELETE /admin/messages/:messageID` → 204: remove a message and its
///   reviews. 404 if it is already gone.
/// - `DELETE /admin/activities/:activityID` → 204: remove an activity with
///   its members and chat (for a reported activity whose content slipped
///   past the filter). 404 if it is already gone.
struct AdminController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let admin = routes.grouped("admin")
            .grouped(
                SessionAuthenticator(), AuthenticatedUser.guardMiddleware(), ModeratorMiddleware())
        admin.get("reports", use: reports)
        admin.delete("messages", ":messageID", use: removeMessage)
        admin.delete("activities", ":activityID", use: removeActivity)
    }

    @Sendable
    func reports(request: Request) async throws -> ModerationQueue {
        // Messages with at least one "report" review, and how many.
        let reports = try await MessageReviewModel.query(on: request.db)
            .filter(\.$decision == FlagDecision.report.rawValue)
            .all()
        var counts: [UUID: Int] = [:]
        for report in reports { counts[report.$message.id, default: 0] += 1 }
        guard !counts.isEmpty else { return ModerationQueue(messages: []) }

        let messages = try await ChatMessageModel.query(on: request.db)
            .filter(\.$id ~~ Array(counts.keys))
            .all()
        let queue =
            try messages
            .map { message -> ModeratedMessage in
                let id = try message.requireID()
                guard let sentAt = message.sentAt else {
                    throw StoredValueError(
                        table: ChatMessageModel.schema, column: "sent_at", value: "null")
                }
                return ModeratedMessage(
                    id: ChatMessageID(id),
                    activityID: ActivityID(message.$activity.id),
                    authorID: UserID(message.$author.id),
                    body: message.body,
                    sentAt: sentAt,
                    reports: counts[id] ?? 0)
            }
            .sorted { ($0.reports, $0.sentAt) > ($1.reports, $1.sentAt) }
        return ModerationQueue(messages: queue)
    }

    @Sendable
    func removeMessage(request: Request) async throws -> HTTPStatus {
        let messageID = try request.parameters.require("messageID", as: UUID.self)
        guard let message = try await ChatMessageModel.find(messageID, on: request.db) else {
            throw Abort(.notFound)
        }
        try await message.delete(on: request.db)  // message_reviews cascade
        return .noContent
    }

    @Sendable
    func removeActivity(request: Request) async throws -> HTTPStatus {
        let activityID = try request.parameters.require("activityID", as: UUID.self)
        guard let activity = try await ActivityModel.find(activityID, on: request.db) else {
            throw Abort(.notFound)
        }
        try await activity.delete(on: request.db)  // members and chat cascade
        return .noContent
    }
}

extension ModerationQueue: Content {}
