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
                    // Geohash of the centre of the organiser's released cell
                    // (`region_cell`), the discover index. Not a position.
                    "activities.region_geohash",
                ])

            let spatial = Set(
                columns.filter { ["geometry", "geography"].contains($0.type) }.map(\.description))
            XCTAssertEqual(spatial, ["activities.meeting_location"])
        }
    }

    /// Foreign keys in the current schema as "table.column → delete rule".
    private func foreignKeys(_ app: Application) async throws -> [String: String] {
        let schema = try await app.currentSchema()
        let rows = try await app.sql.raw(
            """
            SELECT kcu.table_name, kcu.column_name, rc.delete_rule
            FROM information_schema.referential_constraints rc
            JOIN information_schema.key_column_usage kcu
              ON kcu.constraint_schema = rc.constraint_schema
             AND kcu.constraint_name = rc.constraint_name
            WHERE rc.constraint_schema = \(bind: schema)
            """
        ).all()
        var keys: [String: String] = [:]
        for row in rows {
            let table = try row.decode(column: "table_name", as: String.self)
            let column = try row.decode(column: "column_name", as: String.self)
            keys["\(table).\(column)"] = try row.decode(column: "delete_rule", as: String.self)
        }
        return keys
    }

    /// Step 16, account deletion (nDSG): `DELETE /me` deletes one row in
    /// `users` and relies on the cascades. A foreign key without
    /// `ON DELETE CASCADE` would either block the deletion or keep rows of a
    /// deleted user, so a new table must cascade or be decided on explicitly.
    func testEveryForeignKeyCascadesOnDelete() async throws {
        try await withTestApp { app in
            let keys = try await foreignKeys(app)
            XCTAssertEqual(keys.count, 12, "a new foreign key: check it reaches users")
            XCTAssertEqual(keys.filter { $0.value != "CASCADE" }, [:])
        }
    }

    /// The check above sees a foreign key that does not cascade.
    func testForeignKeyCheckSeesANonCascadingKey() async throws {
        try await withTestApp { app in
            try await app.sql.raw(
                "CREATE TABLE notes (id uuid PRIMARY KEY, user_id uuid REFERENCES users (id))"
            ).run()
            let keys = try await foreignKeys(app)
            XCTAssertEqual(keys["notes.user_id"], "NO ACTION")
        }
    }

    func testExpectedTablesExist() async throws {
        try await withTestApp { app in
            let tables = Set(try await columns(app).map(\.table))
            XCTAssertEqual(
                tables,
                [
                    "users", "user_skills", "activities", "activity_members", "chat_messages",
                    "message_reviews", "user_identities", "sessions", "blocks",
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
