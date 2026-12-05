import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 31, monotonicity (exposé metamorphic relations): adding a block never
/// adds visibility, and raising the reach never removes an activity that was
/// already clearly inside the reach (outside the jitter band).
///
/// The other Phase 4 acceptance scenarios are covered elsewhere and named
/// here so the mapping is not lost:
/// - N1 (block → invisible, join 403, no chat): `SafetyTests`.
/// - N2 (another country → not discovered): `ActivityTests.testDiscoverFollowsTheReach`.
/// - N4 (restricted term → 422): `ActivityTests.testRestrictedTermsAreRefused`.
/// - N5 (chat by a non-member / guessed id → 403): `ChatTests`, `RouteGuardTests`.
/// - P3 (leaving revokes chat at once): `ChatTests.testOnlyMembersUseTheChat`.
final class MonotonicityTests: XCTestCase {
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!
    // Three towns, each clearly more than the jitter band apart, so a change
    // in the result is the rule, not noise: Bern, Thun (~25 km), Munich (~340 km).
    private static let bern = PositionUpdate(latitude: 46.948, longitude: 7.447)
    private static let thun = PositionUpdate(latitude: 46.758, longitude: 7.628)
    private static let munich = PositionUpdate(latitude: 48.137, longitude: 11.575)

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
        let session = try decode(AuthSession.self, response)
        let saved = try await send(
            app, .PUT, "me/profile", token: session.token,
            json: ProfileUpdate(displayName: subject.capitalized, skills: [], countries: []))
        XCTAssertEqual(saved.status, .ok)
        return session
    }

    private func position(
        _ app: Application, _ session: AuthSession, _ place: PositionUpdate
    ) async throws {
        let response = try await send(app, .PUT, "me/position", token: session.token, json: place)
        XCTAssertEqual(response.status, .ok)
    }

    private func organiser(
        _ app: Application, _ subject: String, at place: PositionUpdate
    ) async throws -> ActivityID {
        let session = try await user(app, subject)
        try await position(app, session, place)
        let created = try await send(
            app, .POST, "activities", token: session.token,
            json: NewActivity(
                kind: .canyoning, title: "\(subject) tour", description: "A day out.",
                requiredLevel: .intermediate, startsAt: Date().addingTimeInterval(86_400),
                meetingPoint: MeetingPoint(
                    latitude: place.latitude, longitude: place.longitude, label: "Meet")))
        XCTAssertEqual(created.status, .ok)
        return try decode(ActivityDetail.self, created).activity.id
    }

    private func discover(
        _ app: Application, _ session: AuthSession, reach: Int
    ) async throws -> Set<ActivityID> {
        let response = try await send(
            app, .GET, "activities?reach=\(reach)", token: session.token)
        XCTAssertEqual(response.status, .ok)
        return Set(try decode(ActivityList.self, response).activities.map(\.id))
    }

    private func block(
        _ app: Application, _ session: AuthSession, _ targetID: UserID
    ) async throws {
        let response = try await send(
            app, .PUT, "me/blocks", token: session.token, json: BlockRequest(userID: targetID))
        XCTAssertEqual(response.status, .noContent)
    }

    // MARK: Monotonicity

    /// Raising the reach never drops an activity that was already found: the
    /// result at a larger reach is a superset.
    func testRaisingReachOnlyAddsActivities() async throws {
        try await withTestApp { app in
            let here = try await organiser(app, "alex", at: Self.bern)  // same cell as viewer
            let near = try await organiser(app, "bo", at: Self.thun)  // ~25 km
            let far = try await organiser(app, "cy", at: Self.munich)  // ~340 km

            let viewer = try await user(app, "di")
            try await position(app, viewer, Self.bern)

            let r10 = try await discover(app, viewer, reach: 10_000)
            let r50 = try await discover(app, viewer, reach: 50_000)
            let r100 = try await discover(app, viewer, reach: 100_000)

            XCTAssertTrue(r10.isSubset(of: r50), "raising reach dropped an activity")
            XCTAssertTrue(r50.isSubset(of: r100), "raising reach dropped an activity")
            XCTAssertTrue(r10.contains(here))
            XCTAssertTrue(r100.contains(near))
            XCTAssertFalse(r100.contains(far), "340 km is out of range at 100 km")
        }
    }

    /// Adding a block never adds visibility: after a block the result is a
    /// subset of before, missing exactly the blocked organiser.
    func testBlockingOnlyRemovesVisibility() async throws {
        try await withTestApp { app in
            let alex = try await organiser(app, "alex", at: Self.bern)
            let bo = try await organiser(app, "bo", at: Self.bern)

            let viewer = try await user(app, "di")
            try await position(app, viewer, Self.bern)
            let before = try await discover(app, viewer, reach: 20_000)
            XCTAssertTrue(before.isSuperset(of: [alex, bo]))

            // Find Alex's organiser id to block.
            let alexModel = try await ActivityModel.find(alex.rawValue, on: app.db)
            let alexOrganiser = UserID(try XCTUnwrap(alexModel).$organiser.id)
            try await block(app, viewer, alexOrganiser)

            let after = try await discover(app, viewer, reach: 20_000)
            XCTAssertTrue(after.isSubset(of: before), "a block added visibility")
            XCTAssertFalse(after.contains(alex), "the blocked organiser is still visible")
            XCTAssertTrue(after.contains(bo), "an unrelated activity disappeared")
        }
    }
}
