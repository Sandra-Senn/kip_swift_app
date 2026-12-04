import Fluent
import Vapor

/// Who may use an activity route.
enum ActivityRole: Sendable {
    /// Members and the organiser, e.g. reading or writing the chat.
    case member
    /// Only the organiser, e.g. editing or cancelling the activity.
    case organiser
}

/// Authorization for routes under `…/:activityID/…` (step 14; exposé test N5,
/// risk R3). Put it behind `SessionAuthenticator` and
/// `AuthenticatedUser.guardMiddleware()`; it checks the signed-in user against
/// the activity in the path and hands the activity to the handler as
/// `request.activity`. Every route registered behind it is checked, so a
/// handler cannot forget the check.
///
/// - Malformed ID: 400.
/// - Unknown activity, or the user lacks the role: 403. Both get the same
///   answer, so the response does not reveal which activity IDs exist.
struct ActivityAccessMiddleware: AsyncMiddleware {
    static let parameter = "activityID"

    let role: ActivityRole

    func respond(
        to request: Request, chainingTo next: any AsyncResponder
    ) async throws -> Response {
        let userID = try request.user.id.rawValue
        guard let raw = request.parameters.get(Self.parameter) else {
            // The route was registered without `:activityID`: a programming error.
            throw Abort(.internalServerError)
        }
        guard let activityID = UUID(uuidString: raw) else { throw Abort(.badRequest) }
        request.storage[CheckedActivityKey.self] = try await ActivityAccess.activity(
            activityID, for: userID, role: role, on: request.db)
        return try await next.respond(to: request)
    }
}

enum ActivityAccess {
    /// The activity if `userID` has `role` in it, otherwise 403. The organiser
    /// counts as a member even without a membership row.
    static func activity(
        _ id: UUID, for userID: UUID, role: ActivityRole, on db: any Database
    ) async throws -> ActivityModel {
        guard let activity = try await ActivityModel.find(id, on: db) else {
            throw Abort(.forbidden)
        }
        if activity.$organiser.id == userID { return activity }
        guard role == .member, try await isMember(userID, of: id, on: db) else {
            throw Abort(.forbidden)
        }
        return activity
    }

    static func isMember(_ userID: UUID, of activityID: UUID, on db: any Database) async throws
        -> Bool
    {
        try await ActivityMemberModel.query(on: db)
            .filter(\.$activity.$id == activityID)
            .filter(\.$user.$id == userID)
            .count() > 0
    }

    /// The message `messageID` if `userID` may review it: it belongs to
    /// `activity` (already checked by the middleware) and `userID` is not its
    /// author, who never sees the flag (ADR-0003). Otherwise 403, also for an
    /// unknown message or one from another activity.
    static func messageToReview(
        _ messageID: UUID, in activity: ActivityModel, by userID: UUID, on db: any Database
    ) async throws -> ChatMessageModel {
        guard let message = try await ChatMessageModel.find(messageID, on: db),
            message.$activity.id == (try activity.requireID()),
            message.$author.id != userID
        else { throw Abort(.forbidden) }
        return message
    }
}

/// Set only by `ActivityAccessMiddleware`, after its check passed.
private struct CheckedActivityKey: StorageKey {
    typealias Value = ActivityModel
}

extension Request {
    /// The activity checked by `ActivityAccessMiddleware`. Throws 500 on a
    /// route without the middleware, so a missing check fails loudly.
    var activity: ActivityModel {
        get throws {
            guard let activity = storage[CheckedActivityKey.self] else {
                throw Abort(.internalServerError)
            }
            return activity
        }
    }
}
