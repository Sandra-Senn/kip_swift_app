import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 14: membership and ownership checks for activities and their chats
/// (exposé test N5, risk R3). The routes here exist only in the test app;
/// they stand in for the chat and organiser routes of Phase 4.
final class AuthorizationTests: XCTestCase {
    /// Organiser, member, outsider, an activity with one message by the member,
    /// and a second activity with a message by the outsider.
    struct World {
        let organiser: String, member: String, outsider: String
        let memberID: UUID
        let activity: UUID, otherActivity: UUID
        let memberMessage: UUID, organiserMessage: UUID, otherMessage: UUID
    }

    private func withWorld(_ body: (Application, World) async throws -> Void) async throws {
        try await withTestApp { app in
            registerProbeRoutes(app)
            let db = app.db
            let (organiser, organiserToken) = try await makeUser(db)
            let (member, memberToken) = try await makeUser(db)
            let (outsider, outsiderToken) = try await makeUser(db)
            let activity = try await makeActivity(db, organiser: organiser, withMemberRow: false)
            try await ActivityMemberModel(activityID: activity, userID: member).save(on: db)
            let other = try await makeActivity(db, organiser: outsider, withMemberRow: true)
            let world = World(
                organiser: organiserToken, member: memberToken, outsider: outsiderToken,
                memberID: member,
                activity: activity, otherActivity: other,
                memberMessage: try await post(db, by: member, in: activity),
                organiserMessage: try await post(db, by: organiser, in: activity),
                otherMessage: try await post(db, by: outsider, in: other))
            try await body(app, world)
        }
    }

    // MARK: Members-only routes

    func testWithoutSessionIs401() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .GET, "probe/\(world.activity)/chat", token: nil, .unauthorized)
            try await assertStatus(
                app, .GET, "probe/\(world.activity)/chat", token: "nonsense", .unauthorized)
        }
    }

    /// N5: B never joined and requests the chat by guessing its ID.
    func testOutsiderGets403ForAnotherActivitysChat() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .GET, "probe/\(world.activity)/chat", token: world.outsider, .forbidden)
        }
    }

    func testMembersAndOrganiserGetTheChat() async throws {
        try await withWorld { app, world in
            for token in [world.member, world.organiser] {
                let response = try await send(
                    app, .GET, "probe/\(world.activity)/chat", token: token)
                XCTAssertEqual(response.status, .ok)
                XCTAssertEqual(response.body.string, world.activity.uuidString)
            }
        }
    }

    /// An unknown ID gets the same answer as a foreign one, so IDs cannot be probed.
    func testUnknownActivityIs403LikeAForeignOne() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .GET, "probe/\(UUID())/chat", token: world.member, .forbidden)
        }
    }

    func testMalformedActivityIDIs400() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .GET, "probe/not-a-uuid/chat", token: world.member, .badRequest)
        }
    }

    /// Leaving revokes chat access at once (plan step 28).
    func testLeavingRevokesAccessImmediately() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .GET, "probe/\(world.activity)/chat", token: world.member, .ok)
            try await ActivityMemberModel.query(on: app.db)
                .filter(\.$activity.$id == world.activity).filter(\.$user.$id == world.memberID)
                .delete()
            try await assertStatus(
                app, .GET, "probe/\(world.activity)/chat", token: world.member, .forbidden)
        }
    }

    // MARK: Organiser-only routes

    func testOnlyTheOrganiserPassesOrganiserRoutes() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .DELETE, "probe/\(world.activity)", token: world.organiser, .noContent)
            try await assertStatus(
                app, .DELETE, "probe/\(world.activity)", token: world.member, .forbidden)
            try await assertStatus(
                app, .DELETE, "probe/\(world.activity)", token: world.outsider, .forbidden)
        }
    }

    // MARK: Reviewing flagged messages (ADR-0003)

    func testRecipientsMayReviewAMessage() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .POST, "probe/\(world.activity)/messages/\(world.memberMessage)/review",
                token: world.organiser, .ok)
            try await assertStatus(
                app, .POST, "probe/\(world.activity)/messages/\(world.organiserMessage)/review",
                token: world.member, .ok)
        }
    }

    /// The author never sees the flag, so they cannot review their own message.
    func testAuthorCannotReviewTheirOwnMessage() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .POST, "probe/\(world.activity)/messages/\(world.memberMessage)/review",
                token: world.member, .forbidden)
        }
    }

    /// A message ID from another activity is refused even for a member of the
    /// activity in the path (IDOR through the nested ID).
    func testMessageFromAnotherActivityIs403() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .POST, "probe/\(world.activity)/messages/\(world.otherMessage)/review",
                token: world.member, .forbidden)
            try await assertStatus(
                app, .POST, "probe/\(world.activity)/messages/\(UUID())/review",
                token: world.member, .forbidden)
        }
    }

    func testOutsiderCannotReviewInAForeignActivity() async throws {
        try await withWorld { app, world in
            try await assertStatus(
                app, .POST, "probe/\(world.activity)/messages/\(world.memberMessage)/review",
                token: world.outsider, .forbidden)
        }
    }

    // MARK: Helpers

    private func registerProbeRoutes(_ app: Application) {
        let signedIn = app.grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
        let activity = signedIn.grouped("probe", ":\(ActivityAccessMiddleware.parameter)")

        activity.grouped(ActivityAccessMiddleware(role: .member)).get("chat") { request in
            try request.activity.requireID().uuidString
        }
        activity.grouped(ActivityAccessMiddleware(role: .organiser)).delete { _ in
            HTTPStatus.noContent
        }
        activity.grouped(ActivityAccessMiddleware(role: .member))
            .post("messages", ":messageID", "review") { request in
                let message = try await ActivityAccess.messageToReview(
                    try request.parameters.require("messageID", as: UUID.self),
                    in: try request.activity, by: try request.user.id.rawValue, on: request.db)
                return try message.requireID().uuidString
            }
    }

    private func makeUser(_ db: any Database) async throws -> (UUID, String) {
        let user = UserModel(displayName: "Alex", countries: ["CH"])
        try await user.save(on: db)
        let token = SessionToken.generate()
        try await SessionModel(
            userID: try user.requireID(), tokenHash: SessionToken.hash(token),
            expiresAt: Date().addingTimeInterval(3_600)
        ).save(on: db)
        return (try user.requireID(), token)
    }

    private func makeActivity(
        _ db: any Database, organiser: UUID, withMemberRow: Bool
    ) async throws -> UUID {
        let activity = ActivityModel(
            organiserID: organiser,
            activity: NewActivity(
                kind: .canyoning, otherName: nil, title: "Saxetbach canyoning",
                description: "Full day.", requiredLevel: .intermediate,
                startsAt: Date().addingTimeInterval(86_400),
                meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park")),
            regionCell: RegionCellID("g1:lv95:5000:0:0:1:2")!)
        try await activity.save(on: db)
        let id = try activity.requireID()
        if withMemberRow {
            try await ActivityMemberModel(activityID: id, userID: organiser).save(on: db)
        }
        return id
    }

    private func post(_ db: any Database, by author: UUID, in activity: UUID) async throws -> UUID {
        let message = ChatMessageModel(
            activityID: activity, authorID: author, message: NewChatMessage(body: "Hi"),
            flag: .possibleHarassment)
        try await message.save(on: db)
        return try message.requireID()
    }

    private func send(
        _ app: Application, _ method: HTTPMethod, _ path: String, token: String?
    ) async throws -> XCTHTTPResponse {
        var headers = HTTPHeaders()
        if let token { headers.bearerAuthorization = BearerAuthorization(token: token) }
        return try await app.testable().sendRequest(method, path, headers: headers)
    }

    private func assertStatus(
        _ app: Application, _ method: HTTPMethod, _ path: String, token: String?,
        _ expected: HTTPResponseStatus, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let response = try await send(app, method, path, token: token)
        XCTAssertEqual(response.status, expected, "\(method) \(path)", file: file, line: line)
    }
}
