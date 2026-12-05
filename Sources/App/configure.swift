import ContentFilter
import Fluent
import FluentPostgresDriver
import JWT
import RegionKit
import UnhingedCore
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

    // Same JSON as the app and the harness: ISO 8601 dates, sorted keys.
    ContentConfiguration.global.use(encoder: UnhingedJSON.makeEncoder(), for: .json)
    ContentConfiguration.global.use(decoder: UnhingedJSON.makeDecoder(), for: .json)

    // Inside Vapor's ErrorMiddleware: validation errors become a 422 with
    // every field error instead of a plain reason.
    app.middleware.use(ValidationFailureMiddleware())

    app.regionQueryBudget = QueryBudget()
    app.regions = try RegionService.fromEnvironment(app.environment)
    app.contentFilter = try ContentFilter.fromEnvironment(
        workingDirectory: app.directory.workingDirectory)
    app.authSettings = try AuthSettings.fromEnvironment(app.environment)
    app.jwt.apple.applicationIdentifier = app.authSettings.appleApplicationIdentifier

    #if TESTING
        // Outside production, drive the region mechanism from the test
        // control plane's clock and seed, so the harness and tests fix time
        // and noise. The key stays the one loaded above. Never a release
        // build (`TESTING`); the release check guards the markers (rule 1).
        if app.environment != .production {
            let clock = TestClock()
            app.testClock = clock
            app.regions = RegionService(key: app.regions.key, controlPlane: clock)
        }
    #endif

    try routes(app)
}
