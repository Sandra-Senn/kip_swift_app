import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 16: guards checked on every registered route, not route by route, so
/// a new route that forgets its guard fails here (exposé tests N3 and N5).
///
/// - Without a valid session every route answers 401, except `publicRoutes`.
/// - A route with a resource ID in its path answers 403 to a signed-in user
///   who has no right to that resource. Today only the probe routes of
///   `AuthorizationTests` have such IDs; Phase 4 routes are checked here as
///   soon as they are registered.
///
/// The self-checks at the bottom register a broken route and make sure the
/// walk reports it, so the walk cannot pass by checking nothing.
final class RouteGuardTests: XCTestCase {
    /// The only routes anyone may call without a session. The `/_test/...`
    /// routes are the test-only sign-in and control plane (steps 13 and 32):
    /// they are compiled only under `TESTING`, so this walk (also `TESTING`)
    /// sees them, while a release build has none of them (rule 1).
    static let publicRoutes: Set<String> = [
        "GET /health",
        "POST /auth/apple",
        "POST /_test/auth/sign-in",
        "POST /_test/reset",
        "POST /_test/clock",
        "POST /_test/seed",
        "GET /_test/truth/users/:userID",
    ]

    /// Path parameters the 403 walk knows how to fill with a resource the
    /// outsider has no right to. A route with any other parameter fails the
    /// walk until the parameter is added here.
    static let resourceParameters: Set<String> = ["activityID", "messageID"]

    // MARK: 401

    func testEveryRouteButThePublicOnesNeedsASession() async throws {
        try await withTestApp { app in
            let expired = try await makeSession(app.db, expiresIn: -60)
            for (label, token) in [
                ("no token", nil), ("unknown token", SessionToken.generate()),
                ("expired token", expired.token),
            ] {
                let leaks = try await routesNotAnswering401(app, token: token)
                XCTAssertEqual(leaks, [], label)
            }
        }
    }

    /// Every entry of `publicRoutes` exists, so the list cannot hide a stale
    /// exception, and the walk has routes to check.
    func testPublicRoutesExistAndOthersAreChecked() async throws {
        try await withTestApp { app in
            let routes = Set(app.routes.all.map(Self.describe))
            XCTAssertEqual(Self.publicRoutes.subtracting(routes), [])
            XCTAssertFalse(routes.subtracting(Self.publicRoutes).isEmpty)
        }
    }

    // MARK: 403

    func testEveryResourceRouteRefusesAnOutsider() async throws {
        try await withTestApp { app in
            let problems = try await resourceRoutesNotAnswering403(app)
            XCTAssertEqual(problems, [])
        }
    }

    // MARK: Self-checks of the walks

    func testWalkReportsARouteWithoutSessionGuard() async throws {
        try await withTestApp { app in
            app.get("leak") { _ in "open" }
            let leaks = try await routesNotAnswering401(app, token: nil)
            XCTAssertEqual(leaks, ["GET /leak → 200 OK"])
        }
    }

    /// A route behind the session guard but without `ActivityAccessMiddleware`
    /// lets any signed-in user read any activity (IDOR).
    func testWalkReportsAResourceRouteWithoutAccessCheck() async throws {
        try await withTestApp { app in
            app.grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
                .get("activities", ":activityID", "leak") { _ in "open" }
            app.grouped(
                SessionAuthenticator(), AuthenticatedUser.guardMiddleware(),
                ActivityAccessMiddleware(role: .member)
            )
            .get("activities", ":activityID", "guarded") { _ in "ok" }

            let problems = try await resourceRoutesNotAnswering403(app)
            XCTAssertEqual(problems, ["GET /activities/:activityID/leak → 200 OK"])
        }
    }

    func testWalkReportsAnUnknownParameter() async throws {
        try await withTestApp { app in
            app.grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
                .get("users", ":userID") { _ in "open" }
            let problems = try await resourceRoutesNotAnswering403(app)
            XCTAssertEqual(
                problems,
                ["GET /users/:userID: unknown parameter userID, add it to resourceParameters"])
        }
    }

    // MARK: Walks

    static func describe(_ route: Route) -> String {
        "\(route.method.rawValue) /" + route.path.map(\.description).joined(separator: "/")
    }

    private static func parameters(of route: Route) -> [String] {
        route.path.compactMap {
            if case .parameter(let name) = $0 { return name }
            return nil
        }
    }

    /// The path of `route` with every parameter replaced by `values[name]`.
    private static func path(of route: Route, values: [String: String]) -> String {
        route.path.map { component in
            switch component {
            case .constant(let text): text
            case .parameter(let name): values[name] ?? UUID().uuidString
            case .anything, .catchall: "x"
            }
        }.joined(separator: "/")
    }

    /// Non-public routes that do not answer 401 with `token`, as
    /// "METHOD /path → status". Parameters get random IDs: the session
    /// guard must answer before anything looks at them.
    private func routesNotAnswering401(_ app: Application, token: String?) async throws
        -> [String]
    {
        var leaks: [String] = []
        for route in app.routes.all where !Self.publicRoutes.contains(Self.describe(route)) {
            let status = try await send(
                app, route.method, Self.path(of: route, values: [:]), token: token
            ).status
            if status != .unauthorized {
                leaks.append("\(Self.describe(route)) → \(status)")
            }
        }
        return leaks.sorted()
    }

    /// Routes with a resource ID that do not answer 403 to an outsider. The
    /// IDs are real: an activity of another user and a message in it.
    private func resourceRoutesNotAnswering403(_ app: Application) async throws -> [String] {
        let db = app.db
        let owner = try await makeSession(db, expiresIn: 3_600)
        let outsider = try await makeSession(db, expiresIn: 3_600)
        let activity = try await makeActivity(db, organiser: owner.userID)
        let message = ChatMessageModel(
            activityID: activity, authorID: owner.userID, message: NewChatMessage(body: "Hi"),
            flag: nil)
        try await message.save(on: db)
        let values = [
            "activityID": activity.uuidString, "messageID": try message.requireID().uuidString,
        ]

        var problems: [String] = []
        for route in app.routes.all where !Self.publicRoutes.contains(Self.describe(route)) {
            let names = Self.parameters(of: route)
            if let unknown = names.first(where: { !Self.resourceParameters.contains($0) }) {
                problems.append(
                    "\(Self.describe(route)): unknown parameter \(unknown), add it to resourceParameters"
                )
                continue
            }
            guard !names.isEmpty else { continue }
            let status = try await send(
                app, route.method, Self.path(of: route, values: values), token: outsider.token
            ).status
            if status != .forbidden {
                problems.append("\(Self.describe(route)) → \(status)")
            }
        }
        return problems.sorted()
    }

    // MARK: Fixtures

    private func send(
        _ app: Application, _ method: HTTPMethod, _ path: String, token: String?
    ) async throws -> XCTHTTPResponse {
        var headers = HTTPHeaders()
        if let token { headers.bearerAuthorization = BearerAuthorization(token: token) }
        return try await app.testable().sendRequest(method, path, headers: headers)
    }

    /// A user with a profile and a session that expires in `expiresIn` seconds.
    private func makeSession(_ db: any Database, expiresIn: TimeInterval) async throws
        -> (userID: UUID, token: String)
    {
        let user = UserModel(displayName: "Alex", countries: ["CH"])
        try await user.save(on: db)
        let token = SessionToken.generate()
        try await SessionModel(
            userID: try user.requireID(), tokenHash: SessionToken.hash(token),
            expiresAt: Date().addingTimeInterval(expiresIn)
        ).save(on: db)
        return (try user.requireID(), token)
    }

    private func makeActivity(_ db: any Database, organiser: UUID) async throws -> UUID {
        let activity = ActivityModel(
            organiserID: organiser,
            activity: NewActivity(
                kind: .canyoning, otherName: nil, title: "Saxetbach canyoning",
                description: "Full day.", requiredLevel: .intermediate,
                startsAt: Date().addingTimeInterval(86_400),
                meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park")),
            regionCell: RegionCellID("g1:lv95:5000:0:0:1:2")!)
        try await activity.save(on: db)
        return try activity.requireID()
    }
}
