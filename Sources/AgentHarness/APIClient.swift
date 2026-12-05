import AsyncHTTPClient
import Foundation
import NIOCore
import NIOFoundationCompat
import NIOHTTP1
import UnhingedCore

/// A thin async HTTP client for the Unhinged backend, speaking the same
/// DTOs (`UnhingedCore`) and JSON encoding the server uses. The agents and,
/// later, the scenario runner (step 35) drive the server through it.
///
/// It covers the whole public API plus the test control plane (`/_test/...`,
/// step 32), which exists only outside production. A call that returns an
/// unexpected status throws `APIError` with the body, so a scenario failure
/// says what the server actually answered.
///
/// The client is a value type: `authenticated(as:)` returns a copy that
/// carries one agent's bearer token, so several agents can share one
/// `HTTPClient` without sharing a session.
struct APIClient: Sendable {
    /// e.g. `http://127.0.0.1:8080`, without a trailing slash.
    let baseURL: String
    let http: HTTPClient
    /// The bearer token sent with every request, or nil for an anonymous one.
    var bearer: String?

    init(baseURL: String, http: HTTPClient, bearer: String? = nil) {
        self.baseURL = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        self.http = http
        self.bearer = bearer
    }

    /// A copy of this client that sends `session`'s bearer token.
    func authenticated(as session: AuthSession) -> APIClient {
        APIClient(baseURL: baseURL, http: http, bearer: session.token)
    }

    // MARK: Test control plane (step 32; outside production only)

    /// `POST /_test/reset`: delete every account and reset the test clock.
    func reset() async throws {
        _ = try await send(.POST, "/_test/reset", expect: .noContent)
    }

    /// `POST /_test/clock`: set the clock the region mechanism runs on. The
    /// instant is encoded with the same `.iso8601` strategy the server uses.
    func setClock(_ now: Date) async throws {
        _ = try await send(.POST, "/_test/clock", body: TestClockBody(now: now), expect: .noContent)
    }

    /// `POST /_test/seed`: set the region noise seed, for reproducible draws.
    func setSeed(_ seed: UInt64) async throws {
        _ = try await send(.POST, "/_test/seed", body: TestSeed(seed: seed), expect: .noContent)
    }

    /// `GET /_test/truth/users/:id`: the server-side ground truth for a user,
    /// or nil if the account does not exist. Never a coordinate (step 32).
    func truth(of userID: UserID) async throws -> GroundTruth? {
        let (status, data) = try await send(
            .GET, "/_test/truth/users/\(userID.rawValue.uuidString)")
        if status == .notFound { return nil }
        try require(status, .ok, .GET, "/_test/truth")
        return try decode(GroundTruth.self, data)
    }

    // MARK: Auth

    /// `POST /_test/auth/sign-in`: sign in without Apple (test only).
    func signIn(subject: String, birthDate: CalendarDate) async throws -> AuthSession {
        try await decoded(
            .POST, "/_test/auth/sign-in",
            body: TestSignIn(subject: subject, birthDate: birthDate))
    }

    /// `GET /me`: the signed-in account.
    func me() async throws -> User { try await decoded(.GET, "/me") }

    // MARK: Profile and position

    /// `PUT /me/profile`: create or change the signed-in user's profile.
    func saveProfile(_ update: ProfileUpdate) async throws -> Profile {
        try await decoded(.PUT, "/me/profile", body: update)
    }

    /// `PUT /me/position`: report a position once and get the released cell.
    func updatePosition(_ position: PositionUpdate) async throws -> RegionRelease {
        try await decoded(.PUT, "/me/position", body: position)
    }

    // MARK: Activities

    /// `POST /activities`: create an activity at the organiser's current cell.
    func createActivity(_ activity: NewActivity) async throws -> ActivityDetail {
        try await decoded(.POST, "/activities", body: activity)
    }

    /// `GET /activities?reach=<metres>`: discover activities within reach.
    func discover(reachMetres: Int) async throws -> ActivityList {
        try await decoded(.GET, "/activities", query: [("reach", String(reachMetres))])
    }

    /// `GET /activities/:id`: an activity as a member sees it.
    func activity(_ id: ActivityID) async throws -> ActivityDetail {
        try await decoded(.GET, "/activities/\(id.rawValue.uuidString)")
    }

    /// `PUT /activities/:id/membership`: join an activity.
    func join(_ id: ActivityID) async throws -> ActivityDetail {
        try await decoded(.PUT, "/activities/\(id.rawValue.uuidString)/membership")
    }

    /// `DELETE /activities/:id/membership`: leave an activity.
    func leave(_ id: ActivityID) async throws {
        _ = try await send(
            .DELETE, "/activities/\(id.rawValue.uuidString)/membership", expect: .noContent)
    }

    // MARK: Group chat

    /// `GET /activities/:id/messages?after=<messageID>`: the next page of
    /// chat, oldest first. Pass the id of the last message already seen.
    func messages(in activity: ActivityID, after: ChatMessageID? = nil) async throws -> ChatPage {
        let query = after.map { [("after", $0.rawValue.uuidString)] } ?? []
        return try await decoded(
            .GET, "/activities/\(activity.rawValue.uuidString)/messages", query: query)
    }

    /// `POST /activities/:id/messages`: post to the group chat.
    func post(_ message: NewChatMessage, to activity: ActivityID) async throws -> ChatMessage {
        try await decoded(
            .POST, "/activities/\(activity.rawValue.uuidString)/messages", body: message)
    }

    /// `POST /activities/:id/messages/:messageID/review`: a recipient's
    /// keep/report decision on a flagged message.
    func review(
        _ message: ChatMessageID, in activity: ActivityID, _ decision: FlagDecision
    ) async throws -> ChatMessage {
        try await decoded(
            .POST,
            "/activities/\(activity.rawValue.uuidString)/messages/\(message.rawValue.uuidString)/review",
            body: FlaggedMessageReview(decision: decision))
    }

    // MARK: Blocks

    /// `GET /me/blocks`: the signed-in user's own blocks.
    func blocks() async throws -> BlockList { try await decoded(.GET, "/me/blocks") }

    /// `PUT /me/blocks`: block a user (invisible to them).
    func block(_ userID: UserID) async throws {
        _ = try await send(
            .PUT, "/me/blocks", body: BlockRequest(userID: userID), expect: .noContent)
    }

    /// `DELETE /me/blocks`: unblock a user.
    func unblock(_ userID: UserID) async throws {
        _ = try await send(
            .DELETE, "/me/blocks", body: BlockRequest(userID: userID), expect: .noContent)
    }

    // MARK: Moderation (moderators only)

    /// `GET /admin/reports`: the moderation queue, most-reported first.
    func reports() async throws -> ModerationQueue { try await decoded(.GET, "/admin/reports") }

    /// `DELETE /admin/messages/:id`: remove a reported message.
    func removeMessage(_ id: ChatMessageID) async throws {
        _ = try await send(
            .DELETE, "/admin/messages/\(id.rawValue.uuidString)", expect: .noContent)
    }

    /// `DELETE /admin/activities/:id`: remove a whole activity.
    func removeActivity(_ id: ActivityID) async throws {
        _ = try await send(
            .DELETE, "/admin/activities/\(id.rawValue.uuidString)", expect: .noContent)
    }

    // MARK: Transport

    /// Sends a request and returns the status and raw body, without checking
    /// the status. Encodes `body` as JSON when present.
    @discardableResult
    private func send(
        _ method: HTTPMethod, _ path: String, query: [(String, String)] = [],
        body: (some Encodable)? = Optional<String>.none
    ) async throws -> (status: HTTPResponseStatus, data: Data) {
        var url = baseURL + path
        if !query.isEmpty {
            url += "?" + query.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&")
        }
        var request = HTTPClientRequest(url: url)
        request.method = method
        request.headers.add(name: "accept", value: "application/json")
        if let bearer {
            request.headers.add(name: "authorization", value: "Bearer \(bearer)")
        }
        if let body {
            let data = try UnhingedJSON.makeEncoder().encode(body)
            request.headers.add(name: "content-type", value: "application/json")
            request.body = .bytes(ByteBuffer(data: data))
        }
        let response = try await http.execute(request, timeout: .seconds(30))
        let buffer = try await response.body.collect(upTo: 8 * 1024 * 1024)
        return (response.status, Data(buffer: buffer))
    }

    /// Sends a request, requires a status, and returns the status and body.
    @discardableResult
    private func send(
        _ method: HTTPMethod, _ path: String, query: [(String, String)] = [],
        body: (some Encodable)? = Optional<String>.none, expect: HTTPResponseStatus
    ) async throws -> Data {
        let (status, data) = try await send(method, path, query: query, body: body)
        try require(status, expect, method, path, data)
        return data
    }

    /// Sends a request that returns JSON, requiring HTTP 200, and decodes it.
    private func decoded<T: Decodable>(
        _ method: HTTPMethod, _ path: String, query: [(String, String)] = [],
        body: (some Encodable)? = Optional<String>.none
    ) async throws -> T {
        let data = try await send(method, path, query: query, body: body, expect: .ok)
        return try decode(T.self, data)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try UnhingedJSON.makeDecoder().decode(T.self, from: data)
    }

    private func require(
        _ got: HTTPResponseStatus, _ want: HTTPResponseStatus,
        _ method: HTTPMethod, _ path: String, _ data: Data = Data()
    ) throws {
        guard got == want else {
            throw APIError(
                method: "\(method)", path: path, status: got.code,
                body: String(decoding: data, as: UTF8.self))
        }
    }

    private func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? value
    }
}

/// An unexpected HTTP status from the backend, with the body so a failing
/// scenario is legible.
struct APIError: Error, CustomStringConvertible {
    let method: String
    let path: String
    let status: UInt
    let body: String

    var description: String {
        "\(method) \(path) → HTTP \(status): \(body)"
    }
}

/// Ground truth about a user from `GET /_test/truth/users/:id`. It mirrors
/// the server's `TestTruth`, which lives in the backend's `#if TESTING`
/// code and so cannot be imported here. Never carries a coordinate.
struct GroundTruth: Decodable, Sendable {
    var userID: UserID
    var cell: RegionCellID?
    var epoch: Int?
}

/// Request bodies for the test control plane that have no shared DTO.
private struct TestSeed: Encodable { let seed: UInt64 }
private struct TestClockBody: Encodable { let now: Date }
private struct TestSignIn: Encodable {
    let subject: String
    let birthDate: CalendarDate
}

extension CharacterSet {
    /// Query-value characters that need no escaping.
    fileprivate static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}
