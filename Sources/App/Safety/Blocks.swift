import Fluent
import UnhingedCore
import Vapor

/// Blocks between users (step 30; exposé N1). A block is symmetric in
/// effect: if either of a pair blocked the other, they are invisible to each
/// other and cannot join or chat. A block is never shown to the blocked user.
enum Blocks {
    /// Users the signed-in user cannot see or be seen by: everyone they
    /// blocked, plus everyone who blocked them.
    static func hiddenFrom(_ userID: UUID, on db: any Database) async throws -> Set<UUID> {
        async let outgoing = BlockModel.query(on: db)
            .filter(\.$blocker.$id == userID).all().map { $0.$blocked.id }
        async let incoming = BlockModel.query(on: db)
            .filter(\.$blocked.$id == userID).all().map { $0.$blocker.id }
        return Set(try await outgoing).union(try await incoming)
    }

    /// True if `a` and `b` are blocked in either direction. `a == b` is never
    /// blocked, so an organiser is never hidden from their own activity.
    static func blocked(_ a: UUID, _ b: UUID, on db: any Database) async throws -> Bool {
        guard a != b else { return false }
        return try await BlockModel.query(on: db)
            .group(.or) { either in
                either.group(.and) { $0.filter(\.$blocker.$id == a).filter(\.$blocked.$id == b) }
                either.group(.and) { $0.filter(\.$blocker.$id == b).filter(\.$blocked.$id == a) }
            }
            .first() != nil
    }

    /// 403 if `viewer` and the activity's organiser are blocked either way,
    /// so a blocked pair cannot read or write the chat even if a membership
    /// row still exists (N1: "no chat"). The same 403 a non-member gets.
    static func requireNotBlocked(
        _ viewer: UUID, fromOrganiserOf activity: ActivityModel, on db: any Database
    ) async throws {
        if try await blocked(viewer, activity.$organiser.id, on: db) {
            throw Abort(.forbidden)
        }
    }
}
