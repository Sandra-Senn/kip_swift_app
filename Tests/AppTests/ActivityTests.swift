import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 28: position, create, discover, join and leave (exposé scenarios P1,
/// P3, P4, N2 and N4; Appendix G).
///
/// Releases are random, so the places are chosen far enough apart that noise
/// (r₉₀ = c/2 = 2.5 km) cannot change the answer: same town, 25 km, 340 km.
final class ActivityTests: XCTestCase {
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!

    private static let bern = PositionUpdate(latitude: 46.948, longitude: 7.447)
    private static let thun = PositionUpdate(latitude: 46.758, longitude: 7.628)
    private static let munich = PositionUpdate(latitude: 48.137, longitude: 11.575)

    private func newActivity(
        title: String = "Saxetbach canyoning", description: String = "Full day, wetsuits."
    ) -> NewActivity {
        NewActivity(
            kind: .canyoning, title: title, description: description,
            requiredLevel: .intermediate, startsAt: Date().addingTimeInterval(86_400),
            meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park"))
    }

    // MARK: Helpers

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

    /// A signed-in user, with a profile unless `profile` is false.
    private func user(
        _ app: Application, _ subject: String, profile: Bool = true
    ) async throws -> AuthSession {
        struct Body: Encodable {
            let subject: String
            let birthDate: CalendarDate
        }
        let response = try await send(
            app, .POST, "_test/auth/sign-in", json: Body(subject: subject, birthDate: adult))
        XCTAssertEqual(response.status, .ok)
        let session = try decode(AuthSession.self, response)
        if profile {
            let saved = try await send(
                app, .PUT, "me/profile", token: session.token,
                json: ProfileUpdate(displayName: subject.capitalized, skills: [], countries: []))
            XCTAssertEqual(saved.status, .ok)
        }
        return session
    }

    @discardableResult
    private func position(
        _ app: Application, _ session: AuthSession, _ position: PositionUpdate
    ) async throws -> RegionRelease {
        let response = try await send(
            app, .PUT, "me/position", token: session.token, json: position)
        XCTAssertEqual(response.status, .ok)
        return try decode(RegionRelease.self, response)
    }

    /// An activity created by a new organiser at `place`.
    private func organisedActivity(
        _ app: Application, at place: PositionUpdate = bern
    ) async throws -> (organiser: AuthSession, activity: ActivityDetail) {
        let organiser = try await user(app, "alex")
        try await position(app, organiser, place)
        let response = try await send(
            app, .POST, "activities", token: organiser.token, json: newActivity())
        XCTAssertEqual(response.status, .ok)
        return (organiser, try decode(ActivityDetail.self, response))
    }

    private func discover(
        _ app: Application, _ session: AuthSession, reach: Int
    ) async throws -> [ActivityID] {
        let response = try await send(
            app, .GET, "activities?reach=\(reach)", token: session.token)
        XCTAssertEqual(response.status, .ok)
        XCTAssertEqual(
            try FieldAllowList.violations(in: Data(buffer: response.body), for: ActivityList.self),
            [])
        return try decode(ActivityList.self, response).activities.map(\.id)
    }

    private func errors(_ response: XCTHTTPResponse) throws -> [FieldError] {
        XCTAssertEqual(response.status, .unprocessableEntity)
        return try decode(ValidationErrorResponse.self, response).errors
    }

    // MARK: Position

    func testPositionReleasesAStickyCellAndStoresNoPosition() async throws {
        try await withTestApp { app in
            let alex = try await user(app, "alex")
            let first = try await position(app, alex, Self.bern)
            let again = try await position(
                app, alex, PositionUpdate(latitude: 46.950, longitude: 7.450))
            XCTAssertEqual(again, first, "a small move keeps the released cell")

            let found = try await UserModel.find(alex.user.id.rawValue, on: app.db)
            let stored = try XCTUnwrap(found)
            XCTAssertEqual(stored.homeCell, first.region.rawValue)
            XCTAssertEqual(stored.homeEpoch, app.regions.currentEpoch)
            XCTAssertNotNil(app.regions.currentRelease(of: stored))
            XCTAssertFalse(first.region.rawValue.contains("46.9"))

            let profile = try await send(app, .GET, "me", token: alex.token)
            XCTAssertEqual(try decode(User.self, profile).profile?.homeRegion, first.region)
        }
    }

    func testPositionOutOfRangeIsRefused() async throws {
        try await withTestApp { app in
            let alex = try await user(app, "alex")
            let response = try await send(
                app, .PUT, "me/position", token: alex.token,
                json: PositionUpdate(latitude: 91, longitude: 7))
            XCTAssertEqual(try errors(response), [FieldError("latitude", .outOfRange)])
            let found = try await UserModel.find(alex.user.id.rawValue, on: app.db)
            XCTAssertNil(try XCTUnwrap(found).homeCell)
        }
    }

    // MARK: Create

    func testCreateNeedsAPositionAndAProfile() async throws {
        try await withTestApp { app in
            let alex = try await user(app, "alex")
            let withoutPosition = try await send(
                app, .POST, "activities", token: alex.token, json: newActivity())
            XCTAssertEqual(withoutPosition.status, .conflict)

            let sam = try await user(app, "sam", profile: false)
            try await position(app, sam, Self.bern)
            let withoutProfile = try await send(
                app, .POST, "activities", token: sam.token, json: newActivity())
            XCTAssertEqual(withoutProfile.status, .conflict)

            let activities = try await ActivityModel.query(on: app.db).count()
            XCTAssertEqual(activities, 0)
        }
    }

    func testCreatedActivityHasTheOrganisersRegion() async throws {
        try await withTestApp { app in
            let (organiser, detail) = try await organisedActivity(app)
            XCTAssertEqual(detail.organiser.userID, organiser.user.id)
            XCTAssertEqual(detail.activity.title, "Saxetbach canyoning")
            let me = try await send(app, .GET, "me", token: organiser.token)
            XCTAssertEqual(
                detail.activity.region, try decode(User.self, me).profile?.homeRegion,
                "the organiser's cell, not the meeting point's")

            let found = try await ActivityModel.find(detail.activity.id.rawValue, on: app.db)
            let stored = try XCTUnwrap(found)
            XCTAssertEqual(stored.regionGeohash?.count, 4)
        }
    }

    /// N4: a restricted term refuses public text, also as a case, width or
    /// leetspeak variant, and the error names the field, never the term.
    func testRestrictedTermsAreRefused() async throws {
        try await withTestApp { app in
            let alex = try await user(app, "alex")
            try await position(app, alex, Self.bern)
            for title in ["Cocaine canyoning", "C0CAINE canyoning", "ｃｏｃａｉｎｅ canyoning"] {
                let response = try await send(
                    app, .POST, "activities", token: alex.token,
                    json: newActivity(title: title, description: "Sell guns here"))
                XCTAssertEqual(
                    try errors(response),
                    [
                        FieldError("title", .restrictedContent),
                        FieldError("description", .restrictedContent),
                    ], title)
                XCTAssertFalse(String(buffer: response.body).lowercased().contains("cocaine"))
            }
            let activities = try await ActivityModel.query(on: app.db).count()
            XCTAssertEqual(activities, 0)

            let profile = try await send(
                app, .PUT, "me/profile", token: alex.token,
                json: ProfileUpdate(displayName: "Heroin Hal", skills: [], countries: []))
            XCTAssertEqual(try errors(profile), [FieldError("displayName", .restrictedContent)])
        }
    }

    // MARK: Discover

    /// P1, P4 and N2: found nearby, not at 5 km from 25 km away, found again
    /// at 100 km, never from 340 km away.
    func testDiscoverFollowsTheReach() async throws {
        try await withTestApp { app in
            let (_, detail) = try await organisedActivity(app)
            let id = detail.activity.id

            let neighbour = try await user(app, "bo")
            try await position(app, neighbour, Self.bern)
            let nearby = try await discover(app, neighbour, reach: 20_000)
            XCTAssertEqual(nearby, [id])

            let thun = try await user(app, "cy")
            try await position(app, thun, Self.thun)
            let thunAt5km = try await discover(app, thun, reach: 5_000)
            XCTAssertEqual(thunAt5km, [])
            let thunAt100km = try await discover(app, thun, reach: 100_000)
            XCTAssertEqual(thunAt100km, [id])

            let munich = try await user(app, "di")
            try await position(app, munich, Self.munich)
            let fromMunich = try await discover(app, munich, reach: 100_000)
            XCTAssertEqual(fromMunich, [])
        }
    }

    func testDiscoverNeedsAPositionAndAValidReach() async throws {
        try await withTestApp { app in
            let bo = try await user(app, "bo")
            let withoutPosition = try await send(
                app, .GET, "activities?reach=20000", token: bo.token)
            XCTAssertEqual(withoutPosition.status, .conflict)

            try await position(app, bo, Self.bern)
            for query in ["", "?reach=4999", "?reach=100001", "?reach=far"] {
                let response = try await send(app, .GET, "activities\(query)", token: bo.token)
                XCTAssertEqual(response.status, .unprocessableEntity, query)
            }
        }
    }

    func testDiscoverHidesPastActivitiesAndKeepsItsOrder() async throws {
        try await withTestApp { app in
            let (organiser, past) = try await organisedActivity(app)
            var upcoming: Set<ActivityID> = []
            for title in ["Aare float", "Gantrisch hike", "Gurten run"] {
                let response = try await send(
                    app, .POST, "activities", token: organiser.token,
                    json: newActivity(title: title))
                upcoming.insert(try decode(ActivityDetail.self, response).activity.id)
            }
            let found = try await ActivityModel.find(past.activity.id.rawValue, on: app.db)
            let model = try XCTUnwrap(found)
            model.startsAt = Date().addingTimeInterval(-60)
            try await model.save(on: app.db)

            let bo = try await user(app, "bo")
            try await position(app, bo, Self.bern)
            let first = try await discover(app, bo, reach: 20_000)
            XCTAssertEqual(Set(first), upcoming)
            let again = try await discover(app, bo, reach: 20_000)
            XCTAssertEqual(again, first, "stable order")
        }
    }

    // MARK: Join and leave

    /// P1 and P3: join, see the details, leave, and lose access at once.
    func testJoinAndLeave() async throws {
        try await withTestApp { app in
            let (_, detail) = try await organisedActivity(app)
            let path = "activities/\(detail.activity.id.rawValue)"

            let bo = try await user(app, "bo")
            try await position(app, bo, Self.bern)
            let before = try await send(app, .GET, path, token: bo.token)
            XCTAssertEqual(before.status, .forbidden)

            for _ in 0..<2 {
                let join = try await send(app, .PUT, "\(path)/membership", token: bo.token)
                XCTAssertEqual(join.status, .ok)
                XCTAssertEqual(try decode(ActivityDetail.self, join), detail)
            }
            let rows = try await ActivityMemberModel.query(on: app.db).count()
            XCTAssertEqual(rows, 1, "joining twice keeps one membership")
            let member = try await send(app, .GET, path, token: bo.token)
            XCTAssertEqual(member.status, .ok)

            let leave = try await send(app, .DELETE, "\(path)/membership", token: bo.token)
            XCTAssertEqual(leave.status, .noContent)
            let after = try await send(app, .GET, path, token: bo.token)
            XCTAssertEqual(after.status, .forbidden)
            let again = try await send(app, .DELETE, "\(path)/membership", token: bo.token)
            XCTAssertEqual(again.status, .forbidden)
        }
    }

    /// N2 and IDOR: out of reach, without a position, unknown or past
    /// activities all answer 403; a malformed ID 400.
    func testJoinIsRefusedOutsideTheRules() async throws {
        try await withTestApp { app in
            let (_, detail) = try await organisedActivity(app)
            let path = "activities/\(detail.activity.id.rawValue)/membership"

            let munich = try await user(app, "di")
            try await position(app, munich, Self.munich)
            let far = try await send(app, .PUT, path, token: munich.token)
            XCTAssertEqual(far.status, .forbidden)

            let bo = try await user(app, "bo")
            let withoutPosition = try await send(app, .PUT, path, token: bo.token)
            XCTAssertEqual(withoutPosition.status, .forbidden)

            try await position(app, bo, Self.bern)
            let unknown = try await send(
                app, .PUT, "activities/\(UUID().uuidString)/membership", token: bo.token)
            XCTAssertEqual(unknown.status, .forbidden)
            let malformed = try await send(
                app, .PUT, "activities/not-an-id/membership", token: bo.token)
            XCTAssertEqual(malformed.status, .badRequest)

            let found = try await ActivityModel.find(detail.activity.id.rawValue, on: app.db)
            let model = try XCTUnwrap(found)
            model.startsAt = Date().addingTimeInterval(-60)
            try await model.save(on: app.db)
            let past = try await send(app, .PUT, path, token: bo.token)
            XCTAssertEqual(past.status, .forbidden)

            let rows = try await ActivityMemberModel.query(on: app.db).count()
            XCTAssertEqual(rows, 0)
        }
    }

    func testOrganiserIsAMemberAndCannotLeave() async throws {
        try await withTestApp { app in
            let (organiser, detail) = try await organisedActivity(app)
            let path = "activities/\(detail.activity.id.rawValue)"

            let view = try await send(app, .GET, path, token: organiser.token)
            XCTAssertEqual(view.status, .ok)
            let join = try await send(app, .PUT, "\(path)/membership", token: organiser.token)
            XCTAssertEqual(join.status, .ok)
            let rows = try await ActivityMemberModel.query(on: app.db).count()
            XCTAssertEqual(rows, 0, "the organiser needs no membership row")

            let leave = try await send(
                app, .DELETE, "\(path)/membership", token: organiser.token)
            XCTAssertEqual(leave.status, .conflict)
        }
    }
}
