import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 30: block and report. A blocked pair are invisible to each other and
/// cannot join or chat (exposé N1). A moderator reads reported messages and
/// removes content.
final class SafetyTests: XCTestCase {
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!
    private static let bern = PositionUpdate(latitude: 46.948, longitude: 7.447)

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

    @discardableResult
    private func position(
        _ app: Application, _ session: AuthSession, _ place: PositionUpdate = bern
    ) async throws -> RegionRelease {
        let response = try await send(app, .PUT, "me/position", token: session.token, json: place)
        XCTAssertEqual(response.status, .ok)
        return try decode(RegionRelease.self, response)
    }

    private func newActivity() -> NewActivity {
        NewActivity(
            kind: .canyoning, title: "Saxetbach canyoning", description: "Full day.",
            requiredLevel: .intermediate, startsAt: Date().addingTimeInterval(86_400),
            meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park"))
    }

    /// Alex organises an activity near Bern; Bo is positioned nearby.
    private func organiserAndCandidate(_ app: Application) async throws -> (
        alex: AuthSession, bo: AuthSession, id: String
    ) {
        let alex = try await user(app, "alex")
        try await position(app, alex)
        let created = try await send(
            app, .POST, "activities", token: alex.token, json: newActivity())
        let id = try decode(ActivityDetail.self, created).activity.id.rawValue
        let bo = try await user(app, "bo")
        try await position(app, bo)
        return (alex, bo, "activities/\(id)")
    }

    private func block(
        _ app: Application, _ session: AuthSession, _ target: AuthSession
    ) async throws {
        let response = try await send(
            app, .PUT, "me/blocks", token: session.token,
            json: BlockRequest(userID: target.user.id))
        XCTAssertEqual(response.status, .noContent)
    }

    private func discoverIDs(_ app: Application, _ session: AuthSession) async throws
        -> [ActivityID]
    {
        let response = try await send(app, .GET, "activities?reach=20000", token: session.token)
        XCTAssertEqual(response.status, .ok)
        return try decode(ActivityList.self, response).activities.map(\.id)
    }

    private func makeModerator(_ app: Application, _ session: AuthSession) async throws {
        let found = try await UserModel.find(session.user.id.rawValue, on: app.db)
        let user = try XCTUnwrap(found)
        user.isModerator = true
        try await user.save(on: app.db)
    }

    // MARK: Block endpoints

    func testBlockListUnblockAndGuards() async throws {
        try await withTestApp { app in
            let alex = try await user(app, "alex")
            let bo = try await user(app, "bo")

            // Cannot block yourself.
            let selfBlock = try await send(
                app, .PUT, "me/blocks", token: alex.token, json: BlockRequest(userID: alex.user.id))
            XCTAssertEqual(selfBlock.status, .unprocessableEntity)
            // Unknown user.
            let unknown = try await send(
                app, .PUT, "me/blocks", token: alex.token, json: BlockRequest(userID: UserID()))
            XCTAssertEqual(unknown.status, .notFound)

            try await block(app, alex, bo)
            try await block(app, alex, bo)  // idempotent
            let blockCount = try await BlockModel.query(on: app.db).count()
            XCTAssertEqual(blockCount, 1)

            let list = try await send(app, .GET, "me/blocks", token: alex.token)
            XCTAssertEqual(try decode(BlockList.self, list).blocked, [bo.user.id])
            // The block is invisible to the blocked user.
            let boList = try await send(app, .GET, "me/blocks", token: bo.token)
            XCTAssertEqual(try decode(BlockList.self, boList).blocked, [])

            let unblock = try await send(
                app, .DELETE, "me/blocks", token: alex.token, json: BlockRequest(userID: bo.user.id)
            )
            XCTAssertEqual(unblock.status, .noContent)
            let afterUnblock = try await BlockModel.query(on: app.db).count()
            XCTAssertEqual(afterUnblock, 0)
        }
    }

    // MARK: N1 — invisible, join refused, no chat

    func testBlockHidesAndRefusesEitherDirection() async throws {
        for blockerIsOrganiser in [true, false] {
            try await withTestApp { app in
                let (alex, bo, path) = try await organiserAndCandidate(app)
                let beforeBlock = try await discoverIDs(app, bo)
                XCTAssertFalse(beforeBlock.isEmpty, "found before blocking")

                if blockerIsOrganiser {
                    try await block(app, alex, bo)
                } else {
                    try await block(app, bo, alex)
                }

                // Invisible in discover, both directions.
                let afterBlock = try await discoverIDs(app, bo)
                XCTAssertEqual(afterBlock, [])

                // Join refused with the same 403 as an unknown activity.
                let join = try await send(app, .PUT, "\(path)/membership", token: bo.token)
                XCTAssertEqual(join.status, .forbidden)

                // No chat: reading and the detail are 403.
                let chat = try await send(app, .GET, "\(path)/messages", token: bo.token)
                XCTAssertEqual(chat.status, .forbidden)
                let detail = try await send(app, .GET, path, token: bo.token)
                XCTAssertEqual(detail.status, .forbidden)
            }
        }
    }

    /// A block after joining ends chat access at once, even with a membership
    /// row still present.
    func testBlockingAMemberEndsChat() async throws {
        try await withTestApp { app in
            let (alex, bo, path) = try await organiserAndCandidate(app)
            let join = try await send(app, .PUT, "\(path)/membership", token: bo.token)
            XCTAssertEqual(join.status, .ok)
            let before = try await send(app, .GET, "\(path)/messages", token: bo.token)
            XCTAssertEqual(before.status, .ok)

            try await block(app, alex, bo)

            let post = try await send(
                app, .POST, "\(path)/messages", token: bo.token, json: NewChatMessage(body: "Hi"))
            XCTAssertEqual(post.status, .forbidden)
            let read = try await send(app, .GET, "\(path)/messages", token: bo.token)
            XCTAssertEqual(read.status, .forbidden)
            let members = try await ActivityMemberModel.query(on: app.db).count()
            XCTAssertEqual(members, 1)
        }
    }

    // MARK: Moderation

    func testAdminRoutesNeedAModerator() async throws {
        try await withTestApp { app in
            let bo = try await user(app, "bo")
            for (method, path) in [
                (HTTPMethod.GET, "admin/reports"),
                (.DELETE, "admin/messages/\(UUID().uuidString)"),
                (.DELETE, "admin/activities/\(UUID().uuidString)"),
            ] {
                let anon = try await send(app, method, path)
                XCTAssertEqual(anon.status, .unauthorized, path)
                let nonMod = try await send(app, method, path, token: bo.token)
                XCTAssertEqual(nonMod.status, .forbidden, path)
            }
        }
    }

    func testModeratorSeesReportsAndRemovesContent() async throws {
        try await withTestApp { app in
            let (alex, bo, path) = try await organiserAndCandidate(app)
            let join = try await send(app, .PUT, "\(path)/membership", token: bo.token)
            XCTAssertEqual(join.status, .ok)

            // Bo posts a message that is flagged; Alex reports it.
            let posted = try await send(
                app, .POST, "\(path)/messages", token: bo.token,
                json: NewChatMessage(body: "cocaine party"))
            let message = try decode(ChatMessage.self, posted)
            let review = try await send(
                app, .POST, "\(path)/messages/\(message.id.rawValue)/review", token: alex.token,
                json: FlaggedMessageReview(decision: .report))
            XCTAssertEqual(review.status, .ok)

            let mod = try await user(app, "mod")
            try await makeModerator(app, mod)

            let queue = try await send(app, .GET, "admin/reports", token: mod.token)
            XCTAssertEqual(queue.status, .ok)
            XCTAssertEqual(
                try FieldAllowList.violations(
                    in: Data(buffer: queue.body), for: ModerationQueue.self), [])
            let reported = try decode(ModerationQueue.self, queue).messages
            XCTAssertEqual(reported.map(\.id), [message.id])
            XCTAssertEqual(reported.first?.body, "cocaine party")
            XCTAssertEqual(reported.first?.reports, 1)

            // Remove the message; it and its reviews are gone, the queue empty.
            let remove = try await send(
                app, .DELETE, "admin/messages/\(message.id.rawValue)", token: mod.token)
            XCTAssertEqual(remove.status, .noContent)
            let messagesLeft = try await ChatMessageModel.query(on: app.db).count()
            let reviewsLeft = try await MessageReviewModel.query(on: app.db).count()
            XCTAssertEqual(messagesLeft, 0)
            XCTAssertEqual(reviewsLeft, 0)
            let gone = try await send(
                app, .DELETE, "admin/messages/\(message.id.rawValue)", token: mod.token)
            XCTAssertEqual(gone.status, .notFound)

            // Remove the whole activity: members and chat cascade.
            let removeActivity = try await send(
                app, .DELETE, "admin/\(path)", token: mod.token)
            XCTAssertEqual(removeActivity.status, .noContent)
            let activitiesLeft = try await ActivityModel.query(on: app.db).count()
            let membersLeft = try await ActivityMemberModel.query(on: app.db).count()
            XCTAssertEqual(activitiesLeft, 0)
            XCTAssertEqual(membersLeft, 0)
            _ = alex
        }
    }
}
