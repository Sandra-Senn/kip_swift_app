import JWT
import UnhingedCore
import Vapor

/// An external identity whose token has been verified.
struct VerifiedIdentity: Sendable, Hashable {
    let provider: IdentityProvider
    let subject: String
}

/// Verifies Sign in with Apple identity tokens.
///
/// Checks: signature against Apple's published keys (JWKS), issuer
/// `https://appleid.apple.com`, expiry, audience equal to our bundle ID, and
/// that the token's nonce is the SHA-256 of the nonce the client sends.
struct AppleIdentityVerifier: Sendable {
    let applicationIdentifier: String
    private let keys: @Sendable (Request) async throws -> JWTKeyCollection

    /// Uses Apple's JWKS endpoint, cached by the JWT package.
    init(applicationIdentifier: String) {
        self.applicationIdentifier = applicationIdentifier
        self.keys = { request in try await request.application.jwt.apple.keys(on: request) }
    }

    /// Uses fixed keys instead of Apple's, so tests can sign their own tokens.
    init(applicationIdentifier: String, keys: JWTKeyCollection) {
        self.applicationIdentifier = applicationIdentifier
        self.keys = { _ in keys }
    }

    /// Throws 401 `invalidIdentityToken` for any token that fails a check.
    /// Failing to fetch Apple's keys is a server error, not the client's.
    func verify(token: String, nonce: String, on request: Request) async throws
        -> VerifiedIdentity
    {
        let keys = try await keys(request)
        let claims: AppleIdentityToken
        do {
            claims = try await keys.verify(
                token, as: AppleIdentityToken.self, expectedAudience: applicationIdentifier)
        } catch {
            // The token and the error details stay out of the log.
            request.logger.info("Apple identity token rejected")
            throw Abort(.unauthorized, reason: AuthFailure.invalidIdentityToken.rawValue)
        }
        guard !nonce.isEmpty, let claimed = claims.nonce, claimed == Self.nonceHash(nonce) else {
            request.logger.info("Apple identity token rejected: nonce mismatch")
            throw Abort(.unauthorized, reason: AuthFailure.invalidIdentityToken.rawValue)
        }
        return VerifiedIdentity(provider: .apple, subject: claims.subject.value)
    }

    /// Lowercase hex SHA-256, as the app puts it into the Apple request.
    static func nonceHash(_ nonce: String) -> String {
        SHA256.hash(data: Data(nonce.utf8)).hex
    }
}

/// Auth settings, read once at start-up.
struct AuthSettings: Sendable {
    /// The app's bundle ID: the audience of Apple identity tokens.
    var appleApplicationIdentifier: String
    var sessionLifetime: TimeInterval = 30 * 24 * 60 * 60

    /// Reads APPLE_APP_ID. It is required in production; elsewhere a
    /// placeholder is used, since only tests with their own keys verify
    /// tokens there.
    static func fromEnvironment(_ environment: Environment) throws -> AuthSettings {
        if let id = Environment.get("APPLE_APP_ID"), !id.isEmpty {
            return AuthSettings(appleApplicationIdentifier: id)
        }
        if environment == .production {
            throw DatabaseSettings.ConfigurationError.missing("APPLE_APP_ID")
        }
        return AuthSettings(appleApplicationIdentifier: "ch.example.unhinged")
    }
}

extension Application {
    private struct AuthSettingsKey: StorageKey {
        typealias Value = AuthSettings
    }

    private struct AppleVerifierKey: StorageKey {
        typealias Value = AppleIdentityVerifier
    }

    var authSettings: AuthSettings {
        get {
            guard let settings = storage[AuthSettingsKey.self] else {
                fatalError("Auth is not configured; call configure(_:) first")
            }
            return settings
        }
        set { storage[AuthSettingsKey.self] = newValue }
    }

    var appleIdentityVerifier: AppleIdentityVerifier {
        get {
            storage[AppleVerifierKey.self]
                ?? AppleIdentityVerifier(
                    applicationIdentifier: authSettings.appleApplicationIdentifier)
        }
        set { storage[AppleVerifierKey.self] = newValue }
    }
}

extension Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
