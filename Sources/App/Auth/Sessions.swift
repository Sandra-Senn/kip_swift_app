import Fluent
import UnhingedCore
import Vapor

/// The signed-in user of a request, set by `SessionAuthenticator`.
struct AuthenticatedUser: Authenticatable {
    let id: UserID
    let sessionID: UUID
}

/// Opaque bearer tokens: 32 random bytes, base64url. The database keeps
/// only their SHA-256, so a session can be revoked by deleting its row.
enum SessionToken {
    static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).hex
    }
}

/// Logs in the user of a valid, unexpired session token. Without one the
/// request stays anonymous; `AuthenticatedUser.guardMiddleware()` turns
/// that into 401.
struct SessionAuthenticator: AsyncBearerAuthenticator {
    func authenticate(bearer: BearerAuthorization, for request: Request) async throws {
        let session = try await SessionModel.query(on: request.db)
            .filter(\.$tokenHash == SessionToken.hash(bearer.token))
            .first()
        guard let session else { return }
        guard session.expiresAt > Date() else {
            try await session.delete(on: request.db)
            return
        }
        // Sessions are deleted with their user (cascade), so the user exists.
        request.auth.login(
            AuthenticatedUser(id: UserID(session.$user.id), sessionID: try session.requireID()))
    }
}

extension Request {
    /// The signed-in user. Only for routes behind `AuthenticatedUser.guardMiddleware()`.
    var user: AuthenticatedUser {
        get throws { try auth.require(AuthenticatedUser.self) }
    }
}

/// Signs in `identity`: finds its account, or creates one if `birthDate`
/// passes the 18+ gate, then opens a new session.
///
/// Under 18 nothing is stored. The birth date is never stored.
func signIn(_ identity: VerifiedIdentity, birthDate: CalendarDate?, on request: Request)
    async throws -> AuthSession
{
    let now = Date()
    let lifetime = request.application.authSettings.sessionLifetime
    let token = SessionToken.generate()
    let expiresAt = now.addingTimeInterval(lifetime)

    let userID = try await request.db.transaction { db in
        let existing = try await UserIdentityModel.query(on: db)
            .filter(\.$provider == identity.provider.rawValue)
            .filter(\.$subject == identity.subject)
            .first()
        let userID: UUID
        if let existing {
            userID = existing.$user.id
        } else {
            if let refusal = AgeGate.refusal(
                birthDate: birthDate, today: CalendarDate(utcDayOf: now))
            {
                throw Abort(
                    refusal == .invalidBirthDate ? .unprocessableEntity : .forbidden,
                    reason: refusal.rawValue)
            }
            let user = UserModel(displayName: nil, countries: [])
            try await user.create(on: db)
            userID = try user.requireID()
            try await UserIdentityModel(
                userID: userID, provider: identity.provider, subject: identity.subject
            ).create(on: db)
        }
        try await SessionModel(
            userID: userID, tokenHash: SessionToken.hash(token), expiresAt: expiresAt
        ).create(on: db)
        return userID
    }

    return AuthSession(
        token: token, expiresAt: expiresAt, user: try await loadUser(userID, on: request.db))
}

/// The signed-in account with its profile, as returned to its owner.
func loadUser(_ id: UUID, on db: any Database) async throws -> User {
    guard let model = try await UserModel.query(on: db).filter(\.$id == id).with(\.$skills).first()
    else { throw Abort(.unauthorized) }
    return User(id: UserID(id), profile: try model.profile(skills: model.skills))
}
