import Fluent
import Foundation

/// Where a sign-in identity comes from. Stored as its raw value.
enum IdentityProvider: String, Sendable {
    case apple
    #if TESTING
        /// Test-only sign-in without Apple (`TestAuthProvider`).
        case test
    #endif
}

/// The external identity an account signs in with: Apple's stable `sub`
/// for this app. Nothing else from the Apple token (name, email) is kept.
final class UserIdentityModel: Model, @unchecked Sendable {
    static let schema = "user_identities"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: UserModel
    @Field(key: "provider") var provider: String
    @Field(key: "subject") var subject: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(userID: UUID, provider: IdentityProvider, subject: String) {
        self.$user.id = userID
        self.provider = provider.rawValue
        self.subject = subject
    }
}

/// A server session. Only the SHA-256 of the bearer token is stored, so a
/// leaked database does not contain usable tokens.
final class SessionModel: Model, @unchecked Sendable {
    static let schema = "sessions"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: UserModel
    @Field(key: "token_hash") var tokenHash: String
    @Field(key: "expires_at") var expiresAt: Date
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(userID: UUID, tokenHash: String, expiresAt: Date) {
        self.$user.id = userID
        self.tokenHash = tokenHash
        self.expiresAt = expiresAt
    }
}

struct CreateUserIdentities: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(UserIdentityModel.schema)
            .id()
            .field(
                "user_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("provider", .string, .required)
            .field("subject", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "provider", "subject")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(UserIdentityModel.schema).delete()
    }
}

struct CreateSessions: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(SessionModel.schema)
            .id()
            .field(
                "user_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("token_hash", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("created_at", .datetime)
            .unique(on: "token_hash")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(SessionModel.schema).delete()
    }
}
