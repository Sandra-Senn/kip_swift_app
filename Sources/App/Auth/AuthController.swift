import UnhingedCore
import Vapor

/// Sign in with Apple, the current account, and sign-out.
///
/// - `POST /auth/apple` with `SignInRequest` → `AuthSession`
/// - `GET /me` → `User` (needs a session)
/// - `DELETE /auth/session` → 204, ends the current session
struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.post("auth", "apple", use: signInWithApple)

        let signedIn = routes.grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
        signedIn.get("me", use: me)
        signedIn.delete("auth", "session", use: signOut)
    }

    @Sendable
    func signInWithApple(request: Request) async throws -> AuthSession {
        let body = try request.content.decode(SignInRequest.self)
        let identity = try await request.application.appleIdentityVerifier.verify(
            token: body.identityToken, nonce: body.nonce, on: request)
        return try await signIn(identity, birthDate: body.birthDate, on: request)
    }

    @Sendable
    func me(request: Request) async throws -> User {
        try await loadUser(try request.user.id.rawValue, on: request.db)
    }

    @Sendable
    func signOut(request: Request) async throws -> HTTPStatus {
        try await SessionModel.find(try request.user.sessionID, on: request.db)?
            .delete(on: request.db)
        return .noContent
    }
}

extension AuthSession: Content {}
extension User: Content {}
