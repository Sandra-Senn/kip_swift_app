// The file name avoids the release-check markers: release binaries keep
// source file paths even when the file compiles to nothing.
#if TESTING
    import UnhingedCore
    import Vapor

    /// Test-only sign-in without Apple, for local runs, CI and the agent
    /// harness. It exists only in debug builds (`TESTING`) and is registered
    /// only outside production; the release check makes sure of the first.
    ///
    /// `POST /_test/auth/sign-in` with `{"subject": "agent-a", "birthDate": "1990-01-01"}`
    /// → `AuthSession`. Same account rules and 18+ gate as Sign in with Apple.
    struct TestAuthProvider: RouteCollection {
        struct SignInBody: Content {
            var subject: String
            var birthDate: CalendarDate?
        }

        func boot(routes: any RoutesBuilder) throws {
            routes.post("_test", "auth", "sign-in", use: signIn)
        }

        @Sendable
        func signIn(request: Request) async throws -> AuthSession {
            let body = try request.content.decode(SignInBody.self)
            let allowed = body.subject.unicodeScalars.allSatisfy {
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-")
            }
            guard (1...64).contains(body.subject.count), allowed else {
                throw Abort(.badRequest, reason: "subject: 1-64 of A-Z, a-z, 0-9, -")
            }
            return try await App.signIn(
                VerifiedIdentity(provider: .test, subject: body.subject),
                birthDate: body.birthDate, on: request)
        }
    }
#endif
