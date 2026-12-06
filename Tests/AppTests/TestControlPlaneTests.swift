import Fluent
import RegionKit
import UnhingedCore
import XCTVapor

@testable import App

/// Step 32, the test control plane (exposé Appendix H). The harness and the
/// XCTVapor tests must be able to fix time and the region noise and to read
/// ground truth; these tests drive the `/_test/...` routes and check that
/// they actually reach the region mechanism.
///
/// The whole control plane lives in `#if TESTING`; that a release build has
/// none of it is checked separately (rule 1, `release-has-no-test-plane`).
final class TestControlPlaneTests: XCTestCase {
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!
    private static let bern = PositionUpdate(latitude: 46.948, longitude: 7.447)
    // Two instants in different 7-day epochs, so a redraw is forced by the clock.
    private static let t1 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01Z
    private static let t2 = Date(timeIntervalSince1970: 1_780_272_000)  // 2026-06-01Z

    // MARK: Fixtures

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

    private func decode<T: Decodable>(_ type: T.Type, _ response: XCTHTTPResponse) throws -> T {
        try UnhingedJSON.makeDecoder().decode(T.self, from: Data(buffer: response.body))
    }

    private func user(_ app: Application, _ subject: String) async throws -> AuthSession {
        struct Body: Encodable {
            let subject: String
            let birthDate: CalendarDate
        }
        let response = try await send(
            app, .POST, "_test/auth/sign-in", json: Body(subject: subject, birthDate: adult))
        XCTAssertEqual(response.status, .ok)
        return try decode(AuthSession.self, response)
    }

    private func setClock(_ app: Application, _ now: Date) async throws {
        struct Body: Encodable { let now: Date }
        let response = try await send(app, .POST, "_test/clock", json: Body(now: now))
        XCTAssertEqual(response.status, .noContent)
    }

    private func setSeed(_ app: Application, _ seed: UInt64) async throws {
        struct Body: Encodable { let seed: UInt64 }
        let response = try await send(app, .POST, "_test/seed", json: Body(seed: seed))
        XCTAssertEqual(response.status, .noContent)
    }

    @discardableResult
    private func pushPosition(
        _ app: Application, _ session: AuthSession, _ place: PositionUpdate
    ) async throws -> XCTHTTPResponse {
        let response = try await send(app, .PUT, "me/position", token: session.token, json: place)
        XCTAssertEqual(response.status, .ok)
        return response
    }

    private func truth(_ app: Application, _ userID: UserID) async throws -> XCTHTTPResponse {
        try await send(app, .GET, "_test/truth/users/\(userID.rawValue.uuidString)")
    }

    // MARK: Tests

    /// The clock the control plane sets is the clock the region mechanism
    /// runs on: a position pushed at a given instant is stored in that
    /// instant's epoch, and moving the clock to a later epoch forces a redraw.
    func testTheClockDrivesTheStoredEpoch() async throws {
        try await withTestApp { app in
            let session = try await user(app, "agent-a")
            let id = session.user.id

            try await setSeed(app, 7)
            try await setClock(app, Self.t1)
            try await pushPosition(app, session, Self.bern)
            let first = try decode(TestTruth.self, try await truth(app, id))
            XCTAssertEqual(first.epoch, Epoch.index(of: Self.t1))
            XCTAssertNotNil(first.cell)

            try await setClock(app, Self.t2)
            try await pushPosition(app, session, Self.bern)
            let second = try decode(TestTruth.self, try await truth(app, id))
            XCTAssertEqual(second.epoch, Epoch.index(of: Self.t2))
            XCTAssertNotEqual(first.epoch, second.epoch, "the clock did not move the epoch")
        }
    }

    /// The seed makes the noise reproducible: returning to the same instant
    /// and seed, after a draw in another epoch has forced a redraw, snaps the
    /// same position back to the exact same cell.
    func testTheSeedMakesTheDrawReproducible() async throws {
        try await withTestApp { app in
            let session = try await user(app, "agent-a")
            let id = session.user.id

            try await setSeed(app, 42)
            try await setClock(app, Self.t1)
            try await pushPosition(app, session, Self.bern)
            let original = try decode(TestTruth.self, try await truth(app, id))

            // A draw in a later epoch replaces the stored cell.
            try await setClock(app, Self.t2)
            try await pushPosition(app, session, Self.bern)

            // Back to the first instant and seed: the old cell is stale (wrong
            // epoch), so the mechanism redraws — and reproduces the first cell.
            try await setSeed(app, 42)
            try await setClock(app, Self.t1)
            try await pushPosition(app, session, Self.bern)
            let repeated = try decode(TestTruth.self, try await truth(app, id))

            XCTAssertEqual(
                repeated.cell, original.cell, "same seed and instant drew a different cell")
            XCTAssertEqual(repeated.epoch, original.epoch)
        }
    }

    /// Reset deletes every account and clears truth for it.
    func testResetDeletesEveryAccount() async throws {
        try await withTestApp { app in
            let session = try await user(app, "agent-a")
            let id = session.user.id
            try await setClock(app, Self.t1)
            try await pushPosition(app, session, Self.bern)
            let before = try await truth(app, id).status
            XCTAssertEqual(before, .ok)

            let reset = try await send(app, .POST, "_test/reset")
            XCTAssertEqual(reset.status, .noContent)

            let after = try await truth(app, id).status
            XCTAssertEqual(after, .notFound, "the account outlived a reset")
            let remaining = try await UserModel.query(on: app.db).count()
            XCTAssertEqual(remaining, 0, "reset left accounts behind")
        }
    }
}
