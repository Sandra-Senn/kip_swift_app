import Fluent
import UnhingedCore
import Vapor

/// Block and unblock other users (step 30; exposé N1 "block/report").
///
/// - `GET /me/blocks` → `BlockList`: the users you blocked (not who blocked
///   you).
/// - `PUT /me/blocks` with `BlockRequest` → 204: block a user. Idempotent;
///   blocking yourself or an unknown user is refused.
/// - `DELETE /me/blocks` with `BlockRequest` → 204: unblock. Idempotent.
///
/// The target is in the body, not the path, so these routes own no resource
/// id and the route-guard walk (step 16) does not expect a 403 here: any
/// signed-in user may block any other user.
struct BlockController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let blocks = routes.grouped("me", "blocks")
            .grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
        blocks.get(use: list)
        blocks.put(use: block)
        blocks.delete(use: unblock)
    }

    @Sendable
    func list(request: Request) async throws -> BlockList {
        let userID = try request.user.id.rawValue
        let rows = try await BlockModel.query(on: request.db)
            .filter(\.$blocker.$id == userID)
            .sort(\.$createdAt, .ascending)
            .all()
        return BlockList(blocked: rows.map { UserID($0.$blocked.id) })
    }

    @Sendable
    func block(request: Request) async throws -> HTTPStatus {
        let target = try request.content.decode(BlockRequest.self).userID.rawValue
        let userID = try request.user.id.rawValue
        guard target != userID else {
            throw ValidationFailure(errors: [FieldError("userID", .notAllowed)])
        }
        guard try await UserModel.find(target, on: request.db) != nil else {
            throw Abort(.notFound)
        }
        // Idempotent: a second block of the same user changes nothing.
        let existing = try await BlockModel.query(on: request.db)
            .filter(\.$blocker.$id == userID)
            .filter(\.$blocked.$id == target)
            .first()
        if existing == nil {
            try await BlockModel(blockerID: userID, blockedID: target).create(on: request.db)
        }
        return .noContent
    }

    @Sendable
    func unblock(request: Request) async throws -> HTTPStatus {
        let target = try request.content.decode(BlockRequest.self).userID.rawValue
        let userID = try request.user.id.rawValue
        try await BlockModel.query(on: request.db)
            .filter(\.$blocker.$id == userID)
            .filter(\.$blocked.$id == target)
            .delete()
        return .noContent
    }
}

extension BlockList: Content {}
