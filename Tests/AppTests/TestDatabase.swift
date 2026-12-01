import Fluent
import FluentPostgresDriver
import Foundation
import XCTVapor

@testable import App

/// Runs `body` with an app whose database is a fresh, migrated schema in the
/// test database. The schema is dropped afterwards, so tests are isolated and
/// can run in parallel (CI uses `swift test --parallel`).
///
/// Needs PostGIS: `docker compose up -d` locally, a service container in CI.
func withTestApp(_ body: (Application) async throws -> Void) async throws {
    let app = try await Application.make(.testing)
    let schema = "test_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    var failure: (any Error)?
    do {
        var settings = try DatabaseSettings.fromEnvironment(app.environment)
        settings.searchPath = [schema, "public"]
        try await configure(app, database: settings)
        try await app.sql.raw("CREATE SCHEMA \(ident: schema)").run()
        try await app.autoMigrate()
        try await body(app)
    } catch {
        failure = error
    }
    try? await app.sql.raw("DROP SCHEMA IF EXISTS \(ident: schema) CASCADE").run()
    try await app.asyncShutdown()
    if let failure { throw failure }
}

extension Application {
    var sql: any SQLDatabase { db as! any SQLDatabase }

    /// The schema the app's connections create tables in.
    func currentSchema() async throws -> String {
        let row = try await sql.raw("SELECT current_schema() AS name").first()
        return try XCTUnwrap(row).decode(column: "name", as: String.self)
    }
}
