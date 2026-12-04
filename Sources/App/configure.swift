import Fluent
import FluentPostgresDriver
import Vapor

/// Configures the application: middleware, database and routes.
///
/// `database` defaults to the settings in the environment. Migrations are
/// not run here: use `swift run Run migrate` (tests call `autoMigrate()`).
public func configure(_ app: Application, database: DatabaseSettings? = nil) async throws {
    let settings = try database ?? DatabaseSettings.fromEnvironment(app.environment)
    app.databases.use(.postgres(configuration: try settings.postgresConfiguration), as: .psql)
    for migration in AppMigrations.all {
        app.migrations.add(migration)
    }
    try routes(app)
}
