import Fluent
import FluentPostgresDriver
import UnhingedCore
import XCTVapor

@testable import App

/// Checks on the database schema itself, independent of any data.
final class SchemaTests: XCTestCase {
    private struct Column: Hashable, CustomStringConvertible {
        let table: String
        let name: String
        let type: String
        var description: String { "\(table).\(name)" }
    }

    private func columns(_ app: Application) async throws -> [Column] {
        let schema = try await app.currentSchema()
        let rows = try await app.sql.raw(
            """
            SELECT table_name, column_name, udt_name FROM information_schema.columns
            WHERE table_schema = \(bind: schema) AND table_name <> '_fluent_migrations'
            """
        ).all()
        return try rows.map {
            Column(
                table: try $0.decode(column: "table_name", as: String.self),
                name: try $0.decode(column: "column_name", as: String.self),
                type: try $0.decode(column: "udt_name", as: String.self))
        }
    }

    /// Exposé: "No exact user location is shared or stored." The only
    /// coordinates in the database are activity meeting points (places).
    func testOnlyMeetingPointsStoreCoordinates() async throws {
        try await withTestApp { app in
            let columns = try await columns(app)
            XCTAssertFalse(columns.isEmpty)

            let coordinateLike = Set(
                columns.filter { FieldAllowList.looksLikeCoordinate($0.name) }.map(\.description))
            XCTAssertEqual(
                coordinateLike,
                [
                    "activities.meeting_latitude", "activities.meeting_longitude",
                    "activities.meeting_location",
                ])

            let spatial = Set(
                columns.filter { ["geometry", "geography"].contains($0.type) }.map(\.description))
            XCTAssertEqual(spatial, ["activities.meeting_location"])
        }
    }

    func testExpectedTablesExist() async throws {
        try await withTestApp { app in
            let tables = Set(try await columns(app).map(\.table))
            XCTAssertEqual(
                tables,
                [
                    "users", "user_skills", "activities", "activity_members", "chat_messages",
                    "message_reviews", "user_identities", "sessions",
                ])
        }
    }

    func testMigrationsRevertAndRerun() async throws {
        try await withTestApp { app in
            try await app.autoRevert()
            let afterRevert = try await columns(app)
            XCTAssertEqual(afterRevert.map(\.description), [])
            try await app.autoMigrate()
            let afterRerun = try await columns(app)
            XCTAssertFalse(afterRerun.isEmpty)
        }
    }

    func testTestsRefuseANonTestDatabase() {
        let previous = ProcessInfo.processInfo.environment["DATABASE_NAME"]
        setenv("DATABASE_NAME", "unhinged", 1)
        defer {
            if let previous {
                setenv("DATABASE_NAME", previous, 1)
            } else {
                unsetenv("DATABASE_NAME")
            }
        }
        XCTAssertThrowsError(try DatabaseSettings.fromEnvironment(.testing)) { error in
            guard case DatabaseSettings.ConfigurationError.notATestDatabase = error else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }
}
