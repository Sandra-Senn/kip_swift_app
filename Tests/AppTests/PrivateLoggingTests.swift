import Fluent
import Logging
import NIOConcurrencyHelpers
import UnhingedCore
import XCTVapor

@testable import App

/// Step 24: no coordinates in logs or in the database (exposé Appendix G,
/// test L1). Positions are "never persisted or logged"; the only
/// coordinates the database may hold are activity meeting points (rule 4).
final class PrivateLoggingTests: XCTestCase {
    // MARK: Scrubber

    /// Positions in every form the server could produce or receive.
    let positions = [
        "46.948", "-33.8688", "7.4474", "46.94812,7.44741", "46.95, 7.44", "(46.95 7.44)",
        "lat=46.9", "lon: 7", "\"latitude\":46.9", "longitude = -0.12", "LAT=47",
        "easting: 2600000", "2600123.5", "2600123 1199876", "2600123, 1199876",
        "POINT(7.4474 46.948)", "SRID=4326;POINT(7.4474 46.948)", "POINT Z (7.4 46.9 540)",
        "0101000020E6100000E17A14AE47C91D40D7A3703D0A794740",
        "46°56'52.8\"N", "7° 26′ 50″ E", "46.95°N", "46.9°",
    ]

    /// Text that must survive: IDs, times, versions, cells, small numbers.
    let harmless = [
        "GET /me/profile", "200 OK", "Abort.404: Not Found", "4.122.0", "v1.2.345",
        "127.0.0.1", "2026-12-05T10:16:38.123456Z", "10:16:38.123", "took 12 ms",
        "550E8400-E29B-41D4-A716-446655440000", "g1:u33n:5000:4514:4054:-3:1170",
        "g1:lv95:5000:-1200:3400:520:240", "retry after 3540 s", "limit 30 per 3600 s",
        "a3f9c2e17b", "CHF 12.50", "1.5 s", "page 2 of 10", "1234567",
    ]

    func testEveryPositionFormIsRedacted() {
        for text in positions {
            let scrubbed = CoordinateScrubber.scrub("at \(text) now")
            XCTAssertTrue(scrubbed.contains(CoordinateScrubber.placeholder), text)
            XCTAssertFalse(
                scrubbed.contains(where: \.isNumber) && scrubbed != "at \(text) now"
                    && CoordinateScrubber.containsCoordinate(scrubbed),
                "\(text) → \(scrubbed)")
        }
    }

    /// No digit of a coordinate survives, so no precision leaks through a
    /// partial match (e.g. "46.[coordinate]").
    func testNoDigitsOfACoordinateAreLeft() {
        for text in positions {
            let scrubbed = CoordinateScrubber.scrub(text)
            XCTAssertEqual(
                scrubbed.filter(\.isNumber), "",
                "\(text) → \(scrubbed)")
        }
    }

    func testHarmlessTextIsLeftAlone() {
        for text in harmless {
            XCTAssertEqual(CoordinateScrubber.scrub(text), text)
        }
    }

    func testMetadataIsScrubbedByKeyAndByValue() {
        let metadata: Logger.Metadata = [
            "latitude": "46",
            "userLocation": .dictionary(["city": "Bern"]),
            "note": "moved to 46.94812, 7.44741",
            "nested": .array([.string("x 2600123.5"), .stringConvertible(46.94812)]),
            "request-id": "550E8400-E29B-41D4-A716-446655440000",
        ]
        let scrubbed = CoordinateScrubber.scrub(metadata)
        XCTAssertEqual(scrubbed["latitude"], .string(CoordinateScrubber.placeholder))
        XCTAssertEqual(scrubbed["userLocation"], .string(CoordinateScrubber.placeholder))
        XCTAssertEqual(scrubbed["note"], "moved to [coordinate]")
        XCTAssertEqual(scrubbed["nested"], .array(["x [coordinate]", "[coordinate]"]))
        XCTAssertEqual(scrubbed["request-id"], metadata["request-id"])
    }

    // MARK: Handler

    func testHandlerScrubsMessageMetadataProviderAndError() {
        let capture = LogCapture()
        var logger = Logger(label: "test") { _ in
            var handler = ScrubbingLogHandler(wrapping: capture.handler())
            handler.metadataProvider = .init { ["provided": "at 46.94812"] }
            return handler
        }
        logger.logLevel = .trace
        logger[metadataKey: "lon"] = "7.44741"
        struct PositionError: Error, CustomStringConvertible {
            var description: String { "bad position 46.94812, 7.44741" }
        }
        logger.log(
            level: .error, "user at 46.94812, 7.44741", error: PositionError(),
            metadata: ["call": "lat=46.9"])

        let line = capture.text
        XCTAssertFalse(CoordinateScrubber.containsCoordinate(line), line)
        for fragment in ["94812", "44741", "46.9"] {
            XCTAssertFalse(line.contains(fragment), line)
        }
        XCTAssertTrue(line.contains("user at [coordinate]"), line)
        XCTAssertTrue(line.contains("bad position [coordinate]"), line)
        XCTAssertEqual(capture.levels, [.error])
    }

    func testLogLevelAndMetadataAreValuesPerLogger() {
        let capture = LogCapture()
        var first = Logger(label: "a") { _ in ScrubbingLogHandler(wrapping: capture.handler()) }
        first.logLevel = .error
        var second = first
        second.logLevel = .debug
        second[metadataKey: "k"] = "v"
        first.info("dropped")
        second.info("kept")
        XCTAssertEqual(capture.messages, ["kept"])
        XCTAssertNil(first[metadataKey: "k"])
    }

    /// `Run` must bootstrap the scrubbing handler, not Vapor's plain one.
    func testRunBootstrapsTheScrubbingHandler() throws {
        let main = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Run/main.swift")
        let source = try String(contentsOf: main, encoding: .utf8)
        XCTAssertTrue(source.contains("LoggingSystem.bootstrapScrubbingCoordinates(from:"))
        XCTAssertFalse(source.contains("LoggingSystem.bootstrap(from:"))
    }

    // MARK: L1

    /// L1, logs: requests carry positions in path, query, headers and body,
    /// a route logs them in message and metadata, an error carries one,
    /// and the database logs every query with its values at debug level.
    /// Nothing that reaches the log handler contains a coordinate.
    func testL1NoCoordinatesReachTheLogs() async throws {
        try await withTestApp { app in
            let capture = LogCapture()
            app.logger = Logger(label: "l1") { _ in
                ScrubbingLogHandler(wrapping: capture.handler())
            }
            app.logger.logLevel = .trace
            app.post("probe", ":where") { request async throws -> HTTPStatus in
                let body = request.body.string ?? ""
                request.logger.info(
                    "probe at \(request.parameters.get("where") ?? "")",
                    metadata: [
                        "query": .string(request.url.query ?? ""), "body": .string(body),
                        "position": "46.94812, 7.44741",
                    ])
                let organiser = UserModel(displayName: "Alex", countries: ["CH"])
                try await organiser.save(on: request.db)
                try await ActivityModel(
                    organiserID: try organiser.requireID(), activity: Self.activity,
                    regionCell: RegionCellID("g1:lv95:5000:0:0:520:240")!
                ).save(on: request.db)
                throw Abort(.badRequest, reason: "position 46.94812, 7.44741 is out of range")
            }

            var headers = HTTPHeaders()
            headers.add(name: "X-Position", value: "46.94812;7.44741")
            headers.contentType = .json
            let response = try await app.testable().sendRequest(
                .POST, "probe/46.94812,7.44741?lat=46.94812&lon=7.44741", headers: headers,
                body: ByteBuffer(string: #"{"latitude":46.94812,"longitude":7.44741}"#))
            XCTAssertEqual(response.status, .badRequest)

            let log = capture.text
            XCTAssertFalse(CoordinateScrubber.containsCoordinate(log), log)
            for fragment in ["94812", "44741", "48.2", "16.37"] {
                XCTAssertFalse(log.contains(fragment), "\(fragment) in:\n\(log)")
            }
            // The paths above really were logged, so the test checks something.
            XCTAssertTrue(log.contains("probe at [coordinate]"), log)
            XCTAssertTrue(log.contains("position [coordinate] is out of range"), log)
            XCTAssertTrue(log.contains("INSERT INTO \"activities\""), log)
        }
    }

    /// L1, database: after a user signs in, saves a profile and creates an
    /// activity, no row holds a coordinate outside the meeting point. The
    /// same scan with the meeting point included finds it, so the scan
    /// itself works.
    func testL1NoCoordinatesInTheDatabaseOutsideMeetingPoints() async throws {
        try await withTestApp { app in
            struct SignIn: Encodable {
                let subject: String
                let birthDate: CalendarDate
            }
            let signedIn = try await app.testable().sendRequest(
                .POST, "_test/auth/sign-in", headers: ["Content-Type": "application/json"],
                body: ByteBuffer(
                    data: try UnhingedJSON.makeEncoder().encode(
                        SignIn(
                            subject: "l1-agent",
                            birthDate: CalendarDate(year: 1990, month: 1, day: 1)!))))
            XCTAssertEqual(signedIn.status, .ok)
            let session = try UnhingedJSON.makeDecoder().decode(
                AuthSession.self, from: Data(buffer: signedIn.body))
            var headers = HTTPHeaders()
            headers.bearerAuthorization = BearerAuthorization(token: session.token)
            headers.contentType = .json
            let profile = ProfileUpdate(
                displayName: "Alex", skills: [ActivitySkill(kind: .canyoning, level: .advanced)],
                countries: [CountryCode("CH")!])
            let saved = try await app.testable().sendRequest(
                .PUT, "me/profile", headers: headers,
                body: ByteBuffer(data: try UnhingedJSON.makeEncoder().encode(profile)))
            XCTAssertEqual(saved.status, .ok)
            let found = try await UserModel.query(on: app.db).first()
            let user = try XCTUnwrap(found)
            user.homeCell = "g1:u32n:5000:4514:4054:-3:1170"
            try await user.save(on: app.db)
            try await ActivityModel(
                organiserID: try user.requireID(), activity: Self.activity,
                regionCell: RegionCellID("g1:u32n:5000:4514:4054:-3:1170")!
            ).save(on: app.db)

            let meetingPoint: Set<String> = [
                "meeting_latitude", "meeting_longitude", "meeting_location",
            ]
            let findings = try await coordinateFindings(app, excluding: meetingPoint)
            XCTAssertEqual(findings, [], "\(findings)")

            let control = try await coordinateFindings(app, excluding: [])
            XCTAssertTrue(control.contains { $0.hasPrefix("activities:") }, "\(control)")
        }
    }

    // MARK: Helpers

    static let activity = NewActivity(
        kind: .canyoning, title: "Grimsel", description: "Meet at the bus stop",
        requiredLevel: .advanced, startsAt: Date(timeIntervalSince1970: 1_800_000_000),
        meetingPoint: MeetingPoint(latitude: 48.20817, longitude: 16.37382, label: "Bus stop"))

    /// "table: row" for every row of every table in the test schema whose
    /// text, without the `excluding` columns, contains a coordinate.
    private func coordinateFindings(
        _ app: Application, excluding columns: Set<String>
    ) async throws -> [String] {
        let schema = try await app.currentSchema()
        let tables = try await app.sql.raw(
            """
            SELECT table_name FROM information_schema.tables
            WHERE table_schema = \(bind: schema) AND table_type = 'BASE TABLE'
              AND table_name <> '_fluent_migrations'
            """
        ).all().map { try $0.decode(column: "table_name", as: String.self) }
        XCTAssertTrue(tables.contains("activities"))

        var findings: [String] = []
        for table in tables {
            let rows = try await app.sql.raw(
                "SELECT (to_jsonb(t) - \(bind: Array(columns)))::text AS row FROM \(ident: table) t"
            ).all()
            for row in rows {
                let text = try row.decode(column: "row", as: String.self)
                if CoordinateScrubber.containsCoordinate(text) {
                    findings.append("\(table): \(text)")
                }
            }
        }
        return findings
    }
}

/// Collects what reaches the inner log handler, for assertions.
final class LogCapture: Sendable {
    private struct Entry {
        let level: Logger.Level
        let message: String
        let line: String
    }

    private let entries = NIOLockedValueBox<[Entry]>([])

    var text: String { entries.withLockedValue { $0.map(\.line).joined(separator: "\n") } }
    var messages: [String] { entries.withLockedValue { $0.map(\.message) } }
    var levels: [Logger.Level] { entries.withLockedValue { $0.map(\.level) } }

    func handler() -> some LogHandler { Handler(capture: self) }

    private struct Handler: LogHandler {
        let capture: LogCapture
        var metadata: Logger.Metadata = [:]
        var logLevel: Logger.Level = .trace

        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        func log(event: LogEvent) {
            let all = metadata.merging(event.metadata ?? [:]) { _, new in new }
            let line = [
                "\(event.level)", event.message.description,
                all.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(
                    separator: " "),
                event.error.map { "error=\($0)" } ?? "",
            ].joined(separator: " | ")
            capture.entries.withLockedValue {
                $0.append(Entry(level: event.level, message: event.message.description, line: line))
            }
        }
    }
}
