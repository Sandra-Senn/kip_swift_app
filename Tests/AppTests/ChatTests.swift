import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 29: the group chat (`GET`/`POST /activities/:id/messages`, review),
/// members only. A match flags a message for recipients; it is never refused
/// and the author never sees the flag (ADR-0003). P3: leaving ends access.
final class ChatTests: XCTestCase {
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!
    private static let bern = PositionUpdate(latitude: 46.948, longitude: 7.447)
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

    @discardableResult
    private func position(
        _ app: Application, _ session: AuthSession, _ place: PositionUpdate
    ) async throws -> RegionRelease {
        let response = try await send(app, .PUT, "me/position", token: session.token, json: place)
        XCTAssertEqual(response.status, .ok)
        return try decode(RegionRelease.self, response)
    }

    private func newActivity(title: String = "Saxetbach canyoning") -> NewActivity {
        NewActivity(
            kind: .canyoning, title: title, description: "Full day.",
            requiredLevel: .intermediate, startsAt: Date().addingTimeInterval(86_400),
            meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park"))
    }

    /// An activity with its organiser and a joined member, both near Bern.
    private func chat(_ app: Application) async throws -> (
        organiser: AuthSession, member: AuthSession, path: String
    ) {
        let organiser = try await user(app, "alex")
        try await position(app, organiser, Self.bern)
        let created = try await send(
            app, .POST, "activities", token: organiser.token, json: newActivity())
        let id = try decode(ActivityDetail.self, created).activity.id.rawValue

        let member = try await user(app, "bo")
        try await position(app, member, Self.bern)
        let join = try await send(
            app, .PUT, "activities/\(id)/membership", token: member.token)
        XCTAssertEqual(join.status, .ok)
        return (organiser, member, "activities/\(id)")
    }

    @discardableResult
    private func post(
        _ app: Application, _ session: AuthSession, _ path: String, _ body: String
    ) async throws -> ChatMessage {
        let response = try await send(
            app, .POST, "\(path)/messages", token: session.token, json: NewChatMessage(body: body))
        XCTAssertEqual(response.status, .ok)
        return try decode(ChatMessage.self, response)
    }

    private func list(
        _ app: Application, _ session: AuthSession, _ path: String, after: ChatMessageID? = nil
    ) async throws -> [ChatMessage] {
        var query = "\(path)/messages"
        if let after { query += "?after=\(after.rawValue)" }
        let response = try await send(app, .GET, query, token: session.token)
        XCTAssertEqual(response.status, .ok)
        XCTAssertEqual(
            try FieldAllowList.violations(in: Data(buffer: response.body), for: ChatPage.self), [])
        return try decode(ChatPage.self, response).messages
    }

    // MARK: Membership

    /// P3 and N5: only members read or write the chat; leaving ends it at once.
    func testOnlyMembersUseTheChat() async throws {
        try await withTestApp { app in
            let (_, member, path) = try await chat(app)

            let outsider = try await user(app, "di")
            try await position(app, outsider, Self.munich)
            for method in [HTTPMethod.GET, .POST] {
                let response = try await send(
                    app, method, "\(path)/messages", token: outsider.token,
                    json: NewChatMessage(body: "Hi"))
                XCTAssertEqual(response.status, .forbidden)
            }

            try await post(app, member, path, "See you there")
            let leave = try await send(app, .DELETE, "\(path)/membership", token: member.token)
            XCTAssertEqual(leave.status, .noContent)
            let afterLeaving = try await send(app, .GET, "\(path)/messages", token: member.token)
            XCTAssertEqual(afterLeaving.status, .forbidden)
        }
    }

    // MARK: Post, list, polling

    func testPostAndPollInOrder() async throws {
        try await withTestApp { app in
            let (organiser, member, path) = try await chat(app)
            let first = try await post(app, organiser, path, "Meet at the car park")
            let second = try await post(app, member, path, "On my way")

            let all = try await list(app, member, path)
            XCTAssertEqual(all.map(\.body), ["Meet at the car park", "On my way"])
            XCTAssertEqual(all.map(\.id), [first.id, second.id], "oldest first")

            let afterFirst = try await list(app, member, path, after: first.id)
            XCTAssertEqual(afterFirst.map(\.id), [second.id])
            let afterSecond = try await list(app, member, path, after: second.id)
            XCTAssertEqual(afterSecond, [], "nothing newer")
        }
    }

    func testPollingPagesThroughABacklog() async throws {
        try await withTestApp { app in
            let (organiser, member, path) = try await chat(app)
            for index in 0..<(ChatController.pageSize + 5) {
                try await post(app, organiser, path, "message \(index)")
            }
            let firstPage = try await list(app, member, path)
            XCTAssertEqual(firstPage.count, ChatController.pageSize)
            let nextPage = try await list(app, member, path, after: firstPage.last?.id)
            XCTAssertEqual(nextPage.count, 5)
        }
    }

    func testUnknownOrForeignCursorIsRejected() async throws {
        try await withTestApp { app in
            let (_, member, path) = try await chat(app)
            try await post(app, member, path, "Hello")
            for cursor in ["not-a-uuid", UUID().uuidString] {
                let response = try await send(
                    app, .GET, "\(path)/messages?after=\(cursor)", token: member.token)
                XCTAssertEqual(response.status, .unprocessableEntity, cursor)
            }
        }
    }

    // MARK: Flagging (ADR-0003)

    /// A match flags the message for recipients, never for the author, and
    /// the message is delivered either way.
    func testFlaggedMessageIsHiddenFromAuthorShownToRecipients() async throws {
        try await withTestApp { app in
            let (organiser, member, path) = try await chat(app)

            let posted = try await post(app, member, path, "want some cocaine after?")
            XCTAssertNil(posted.flag, "the author never sees the flag")
            XCTAssertNil(posted.yourDecision)

            let clean = try await post(app, member, path, "bring a wetsuit")

            let asRecipient = try await list(app, organiser, path)
            let flagged = try XCTUnwrap(asRecipient.first { $0.id == posted.id })
            XCTAssertEqual(flagged.flag, .possibleHarassment)
            XCTAssertTrue(flagged.needsReview)
            let fine = try XCTUnwrap(asRecipient.first { $0.id == clean.id })
            XCTAssertNil(fine.flag)

            let asAuthor = try await list(app, member, path)
            XCTAssertNil(try XCTUnwrap(asAuthor.first { $0.id == posted.id }).flag)
        }
    }

    // MARK: Review

    func testRecipientKeepsOrReportsAndCanChangeTheirMind() async throws {
        try await withTestApp { app in
            let (organiser, member, path) = try await chat(app)
            let flagged = try await post(app, member, path, "cocaine party")
            let reviewPath = "\(path)/messages/\(flagged.id.rawValue)/review"

            let kept = try await send(
                app, .POST, reviewPath, token: organiser.token,
                json: FlaggedMessageReview(decision: .keep))
            XCTAssertEqual(kept.status, .ok)
            XCTAssertEqual(try decode(ChatMessage.self, kept).yourDecision, .keep)

            // Changing the mind replaces the decision, leaving one row.
            let reported = try await send(
                app, .POST, reviewPath, token: organiser.token,
                json: FlaggedMessageReview(decision: .report))
            XCTAssertEqual(try decode(ChatMessage.self, reported).yourDecision, .report)
            let rows = try await MessageReviewModel.query(on: app.db).count()
            XCTAssertEqual(rows, 1)

            // The decision is the organiser's own; the member never sees it.
            let asAuthor = try await list(app, member, path)
            XCTAssertNil(try XCTUnwrap(asAuthor.first { $0.id == flagged.id }).yourDecision)
            let asRecipient = try await list(app, organiser, path)
            XCTAssertEqual(
                try XCTUnwrap(asRecipient.first { $0.id == flagged.id }).yourDecision, .report)
        }
    }

    /// The author never sees the flag, so they cannot review their own
    /// message; a message id from another activity is refused (IDOR).
    func testReviewIsRefusedForAuthorAndForeignMessage() async throws {
        try await withTestApp { app in
            let (organiser, member, path) = try await chat(app)
            let own = try await post(app, member, path, "cocaine party")
            let ownReview = try await send(
                app, .POST, "\(path)/messages/\(own.id.rawValue)/review", token: member.token,
                json: FlaggedMessageReview(decision: .keep))
            XCTAssertEqual(ownReview.status, .forbidden)

            // A message that belongs to a different activity.
            let other = try await user(app, "cy")
            try await position(app, other, Self.bern)
            let created = try await send(
                app, .POST, "activities", token: other.token, json: newActivity())
            let otherPath =
                "activities/\(try decode(ActivityDetail.self, created).activity.id.rawValue)"
            let otherMessage = try await post(app, other, otherPath, "hello")
            let crossReview = try await send(
                app, .POST, "\(path)/messages/\(otherMessage.id.rawValue)/review",
                token: organiser.token, json: FlaggedMessageReview(decision: .keep))
            XCTAssertEqual(crossReview.status, .forbidden)

            let rows = try await MessageReviewModel.query(on: app.db).count()
            XCTAssertEqual(rows, 0)
        }
    }
}
