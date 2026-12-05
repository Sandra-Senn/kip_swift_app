import Fluent
@testable import RegionKit
import UnhingedCore
import XCTVapor

@testable import App

/// Step 23: region queries over the budget get 429 with Retry-After (exposé
/// attack A4). The probe route stands in for the discover route of step 28.
final class QueryBudgetMiddlewareTests: XCTestCase {
    private func withProbe(
        limit: Int, _ body: (Application) async throws -> Void
    ) async throws {
        try await withTestApp { app in
            app.regionQueryBudget = QueryBudget(limit: limit, window: 3_600)
            app.grouped(
                SessionAuthenticator(), AuthenticatedUser.guardMiddleware(),
                QueryBudgetMiddleware()
            )
            .get("probe", "region") { _ in "ok" }
            try await body(app)
        }
    }

    private func makeSession(_ db: any Database) async throws -> String {
        let user = UserModel(displayName: "Alex", countries: ["CH"])
        try await user.save(on: db)
        let token = SessionToken.generate()
        try await SessionModel(
            userID: try user.requireID(), tokenHash: SessionToken.hash(token),
            expiresAt: Date().addingTimeInterval(3_600)
        ).save(on: db)
        return token
    }

    private func query(_ app: Application, token: String?) async throws -> XCTHTTPResponse {
        var headers = HTTPHeaders()
        if let token { headers.bearerAuthorization = BearerAuthorization(token: token) }
        return try await app.testable().sendRequest(.GET, "probe/region", headers: headers)
    }

    func testQueriesOverTheBudgetAre429WithRetryAfter() async throws {
        try await withProbe(limit: 3) { app in
            let token = try await makeSession(app.db)
            for _ in 0..<3 {
                let allowed = try await query(app, token: token)
                XCTAssertEqual(allowed.status, .ok)
            }
            let refused = try await query(app, token: token)
            XCTAssertEqual(refused.status, .tooManyRequests)
            let retryAfter = try XCTUnwrap(
                refused.headers.first(name: .retryAfter).flatMap(Int.init))
            XCTAssertTrue((3_590...3_600).contains(retryAfter), "\(retryAfter)")
        }
    }

    func testEachAccountHasItsOwnBudget() async throws {
        try await withProbe(limit: 1) { app in
            let alex = try await makeSession(app.db)
            let sam = try await makeSession(app.db)
            let first = try await query(app, token: alex)
            let second = try await query(app, token: alex)
            let other = try await query(app, token: sam)
            XCTAssertEqual(first.status, .ok)
            XCTAssertEqual(second.status, .tooManyRequests)
            XCTAssertEqual(other.status, .ok)
        }
    }

    /// The budget sits behind the session guard: anonymous requests get 401
    /// and spend nothing.
    func testRequestsWithoutSessionAre401AndSpendNothing() async throws {
        try await withProbe(limit: 1) { app in
            for _ in 0..<5 {
                let anonymous = try await query(app, token: nil)
                XCTAssertEqual(anonymous.status, .unauthorized)
            }
            let tracked = await app.regionQueryBudget.trackedKeys
            XCTAssertEqual(tracked, 0)
        }
    }

    func testDefaultBudgetIsThirtyPerHour() async throws {
        try await withTestApp { app in
            XCTAssertEqual(app.regionQueryBudget.limit, 30)
            XCTAssertEqual(app.regionQueryBudget.window, 3_600)
        }
    }
}
