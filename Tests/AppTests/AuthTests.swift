import Fluent
import JWT
import UnhingedCore
import XCTVapor

@testable import App

/// Step 13: Sign in with Apple, sessions, 18+ gate, test-only sign-in.
///
/// Apple's keys are replaced by a key generated per test, so tokens can be
/// signed here; the verification code is the same as in production.
final class AuthTests: XCTestCase {
    private let appID = "ch.example.unhinged"
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!

    // MARK: Helpers

    /// Runs `body` with a test app whose Apple verifier trusts `appleKeys`.
    private func withAuthApp(
        _ body: (Application, JWTKeyCollection) async throws -> Void
    ) async throws {
        try await withTestApp { app in
            let keys = JWTKeyCollection()
            await keys.add(ecdsa: ES256PrivateKey(), kid: "apple")
            app.appleIdentityVerifier = AppleIdentityVerifier(
                applicationIdentifier: appID, keys: keys)
            try await body(app, keys)
        }
    }

    private func appleToken(
        _ keys: JWTKeyCollection, subject: String = "001234.apple-sub", nonce: String? = "n0nce",
        audience: String? = nil, issuer: String = "https://appleid.apple.com",
        expires: Date = Date().addingTimeInterval(600)
    ) async throws -> String {
        let claims = AppleIdentityToken(
            issuer: IssuerClaim(value: issuer),
            audience: AudienceClaim(value: [audience ?? appID]),
            expires: ExpirationClaim(value: expires),
            issuedAt: IssuedAtClaim(value: Date()),
            subject: SubjectClaim(value: subject),
            nonce: nonce.map(AppleIdentityVerifier.nonceHash))
        return try await keys.sign(claims, kid: "apple")
    }

    private func send(
        _ app: Application, _ method: HTTPMethod, _ path: String, token: String? = nil,
        json: (some Encodable)? = String?.none
    ) async throws -> XCTHTTPResponse {
        var headers = HTTPHeaders()
        if let token { headers.bearerAuthorization = BearerAuthorization(token: token) }
        var body: ByteBuffer?
        if let json {
            headers.contentType = .json
            body = ByteBuffer(data: try UnhingedJSON.makeEncoder().encode(json))
        }
        return try await app.testable().sendRequest(method, path, headers: headers, body: body)
    }

    private func signInWithApple(
        _ app: Application, token: String, nonce: String = "n0nce", birthDate: CalendarDate? = nil
    ) async throws -> XCTHTTPResponse {
        try await send(
            app, .POST, "auth/apple",
            json: SignInRequest(identityToken: token, nonce: nonce, birthDate: birthDate))
    }

    private func session(_ response: XCTHTTPResponse) throws -> AuthSession {
        try UnhingedJSON.makeDecoder().decode(AuthSession.self, from: Data(buffer: response.body))
    }

    private func reason(_ response: XCTHTTPResponse) -> String? {
        struct ErrorBody: Decodable { let reason: String }
        return try? JSONDecoder().decode(ErrorBody.self, from: Data(buffer: response.body)).reason
    }

    private func count<M: Model>(_ type: M.Type, _ app: Application) async throws -> Int {
        try await M.query(on: app.db).count()
    }

    // MARK: Sign in with Apple

    func testFirstSignInCreatesAccountAndSession() async throws {
        try await withAuthApp { app, keys in
            let response = try await signInWithApple(
                app, token: try await appleToken(keys), birthDate: adult)
            XCTAssertEqual(response.status, .ok)
            let session = try session(response)
            XCTAssertNil(session.user.profile, "no profile before onboarding")
            XCTAssertGreaterThan(session.expiresAt, Date().addingTimeInterval(29 * 86_400))
            XCTAssertEqual(
                try FieldAllowList.violations(
                    in: Data(buffer: response.body), for: AuthSession.self), [])

            let me = try await send(app, .GET, "me", token: session.token)
            XCTAssertEqual(me.status, .ok)
            let user = try UnhingedJSON.makeDecoder().decode(User.self, from: Data(buffer: me.body))
            XCTAssertEqual(user.id, session.user.id)
        }
    }

    func testSecondSignInFindsSameAccountWithoutBirthDate() async throws {
        try await withAuthApp { app, keys in
            let first = try session(
                try await signInWithApple(app, token: try await appleToken(keys), birthDate: adult))
            let again = try await signInWithApple(app, token: try await appleToken(keys))
            XCTAssertEqual(again.status, .ok)
            let second = try session(again)
            XCTAssertEqual(second.user.id, first.user.id)
            XCTAssertNotEqual(second.token, first.token)
            try await assertEqual(try await count(UserModel.self, app), 1)
        }
    }

    func testOnlyTheTokenHashIsStored() async throws {
        try await withAuthApp { app, keys in
            let session = try session(
                try await signInWithApple(app, token: try await appleToken(keys), birthDate: adult))
            let stored = try await SessionModel.query(on: app.db).all()
            XCTAssertEqual(stored.map(\.tokenHash), [SessionToken.hash(session.token)])
            XCTAssertNotEqual(stored.first?.tokenHash, session.token)
        }
    }

    func testInvalidAppleTokensAreRejected() async throws {
        try await withAuthApp { app, keys in
            let otherKeys = JWTKeyCollection()
            await otherKeys.add(ecdsa: ES256PrivateKey(), kid: "apple")
            let cases: [(String, String)] = [
                ("garbage", "not.a.jwt"),
                ("other app", try await appleToken(keys, audience: "ch.example.other")),
                ("other issuer", try await appleToken(keys, issuer: "https://evil.example")),
                ("expired", try await appleToken(keys, expires: Date().addingTimeInterval(-60))),
                ("wrong signing key", try await appleToken(otherKeys)),
                ("no nonce in token", try await appleToken(keys, nonce: nil)),
                ("nonce mismatch", try await appleToken(keys, nonce: "something-else")),
            ]
            for (name, token) in cases {
                let response = try await signInWithApple(app, token: token, birthDate: adult)
                XCTAssertEqual(response.status, .unauthorized, name)
                XCTAssertEqual(reason(response), AuthFailure.invalidIdentityToken.rawValue, name)
            }
            try await assertEqual(try await count(UserModel.self, app), 0)
        }
    }

    func testEmptyNonceIsRejected() async throws {
        try await withAuthApp { app, keys in
            let response = try await signInWithApple(
                app, token: try await appleToken(keys, nonce: ""), nonce: "", birthDate: adult)
            XCTAssertEqual(response.status, .unauthorized)
        }
    }

    // MARK: 18+ gate

    func testNewAccountNeedsBirthDate() async throws {
        try await withAuthApp { app, keys in
            let response = try await signInWithApple(app, token: try await appleToken(keys))
            XCTAssertEqual(response.status, .forbidden)
            XCTAssertEqual(reason(response), AuthFailure.birthDateRequired.rawValue)
            try await assertEqual(try await count(UserModel.self, app), 0)
        }
    }

    func testUnderageSignUpStoresNothing() async throws {
        try await withAuthApp { app, keys in
            let today = CalendarDate(utcDayOf: Date())
            let seventeen = CalendarDate(year: today.year - 17, month: 1, day: 1)!
            let response = try await signInWithApple(
                app, token: try await appleToken(keys), birthDate: seventeen)
            XCTAssertEqual(response.status, .forbidden)
            XCTAssertEqual(reason(response), AuthFailure.underage.rawValue)
            try await assertEqual(try await count(UserModel.self, app), 0)
            try await assertEqual(try await count(UserIdentityModel.self, app), 0)
            try await assertEqual(try await count(SessionModel.self, app), 0)
        }
    }

    func testFutureBirthDateIsInvalid() async throws {
        try await withAuthApp { app, keys in
            let today = CalendarDate(utcDayOf: Date())
            let future = CalendarDate(year: today.year + 1, month: 1, day: 1)!
            let response = try await signInWithApple(
                app, token: try await appleToken(keys), birthDate: future)
            XCTAssertEqual(response.status, .unprocessableEntity)
            XCTAssertEqual(reason(response), AuthFailure.invalidBirthDate.rawValue)
        }
    }

    // MARK: Sessions

    func testRequestsWithoutValidSessionAre401() async throws {
        try await withAuthApp { app, _ in
            try await assertEqual(try await send(app, .GET, "me").status, .unauthorized)
            try await assertEqual(
                try await send(app, .GET, "me", token: SessionToken.generate()).status,
                .unauthorized)
            try await assertEqual(
                try await send(app, .DELETE, "auth/session").status, .unauthorized)
        }
    }

    func testExpiredSessionIs401AndDeleted() async throws {
        try await withAuthApp { app, keys in
            let session = try session(
                try await signInWithApple(app, token: try await appleToken(keys), birthDate: adult))
            let found = try await SessionModel.query(on: app.db).first()
            let stored = try XCTUnwrap(found)
            stored.expiresAt = Date().addingTimeInterval(-1)
            try await stored.save(on: app.db)

            try await assertEqual(
                try await send(app, .GET, "me", token: session.token).status, .unauthorized)
            try await assertEqual(try await count(SessionModel.self, app), 0)
        }
    }

    func testSignOutEndsOnlyThatSession() async throws {
        try await withAuthApp { app, keys in
            let phone = try session(
                try await signInWithApple(app, token: try await appleToken(keys), birthDate: adult))
            let tablet = try session(
                try await signInWithApple(app, token: try await appleToken(keys)))

            let out = try await send(app, .DELETE, "auth/session", token: phone.token)
            XCTAssertEqual(out.status, .noContent)
            try await assertEqual(
                try await send(app, .GET, "me", token: phone.token).status, .unauthorized)
            try await assertEqual(try await send(app, .GET, "me", token: tablet.token).status, .ok)
        }
    }

    func testAccountDeletionRemovesIdentityAndSessions() async throws {
        try await withAuthApp { app, keys in
            let session = try session(
                try await signInWithApple(app, token: try await appleToken(keys), birthDate: adult))
            try await UserModel.find(session.user.id.rawValue, on: app.db)?.delete(on: app.db)

            try await assertEqual(try await count(UserIdentityModel.self, app), 0)
            try await assertEqual(try await count(SessionModel.self, app), 0)
            try await assertEqual(
                try await send(app, .GET, "me", token: session.token).status, .unauthorized)
        }
    }

    // MARK: Test-only sign-in

    func testTestProviderSignsInWithSameRules() async throws {
        struct Body: Encodable {
            var subject: String
            var birthDate: CalendarDate?
        }
        try await withAuthApp { app, _ in
            let noDate = try await send(
                app, .POST, "_test/auth/sign-in", json: Body(subject: "agent-a"))
            XCTAssertEqual(noDate.status, .forbidden)

            let ok = try await send(
                app, .POST, "_test/auth/sign-in", json: Body(subject: "agent-a", birthDate: adult))
            XCTAssertEqual(ok.status, .ok)
            let session = try session(ok)
            try await assertEqual(try await send(app, .GET, "me", token: session.token).status, .ok)

            let bad = try await send(
                app, .POST, "_test/auth/sign-in", json: Body(subject: "a b", birthDate: adult))
            XCTAssertEqual(bad.status, .badRequest)
        }
    }

    func testTestAndAppleIdentitiesWithSameSubjectAreDifferentAccounts() async throws {
        struct Body: Encodable {
            var subject: String
            var birthDate: CalendarDate?
        }
        try await withAuthApp { app, keys in
            let viaTest = try session(
                try await send(
                    app, .POST, "_test/auth/sign-in",
                    json: Body(subject: "same", birthDate: adult)))
            let viaApple = try session(
                try await signInWithApple(
                    app, token: try await appleToken(keys, subject: "same"), birthDate: adult))
            XCTAssertNotEqual(viaTest.user.id, viaApple.user.id)
        }
    }
}

/// `XCTAssertEqual` for a value that has to be awaited.
private func assertEqual<T: Equatable>(
    _ value: @autoclosure () async throws -> T, _ expected: T, _ message: String = "",
    file: StaticString = #filePath, line: UInt = #line
) async throws {
    let actual = try await value()
    XCTAssertEqual(actual, expected, message, file: file, line: line)
}
