import FluentPostgresDriver
import Vapor

/// Connection settings for PostgreSQL/PostGIS, read from the environment
/// (`.env`, `.env.<environment>` or real environment variables).
public struct DatabaseSettings: Sendable {
    public var hostname: String
    public var port: Int
    public var username: String
    public var password: String
    public var database: String
    /// Schemas to search, first one first. Tests use a fresh schema per test
    /// so they can run in parallel; nil means the server default ("public").
    public var searchPath: [String]?

    public init(
        hostname: String, port: Int, username: String, password: String, database: String,
        searchPath: [String]? = nil
    ) {
        self.hostname = hostname
        self.port = port
        self.username = username
        self.password = password
        self.database = database
        self.searchPath = searchPath
    }

    public enum ConfigurationError: Error, CustomStringConvertible {
        case missing(String)
        case invalid(String)
        case notATestDatabase(String)

        public var description: String {
            switch self {
            case .missing(let name): "Environment variable \(name) is not set"
            case .invalid(let name): "Environment variable \(name) is invalid"
            case .notATestDatabase(let name):
                "Tests must use a database whose name ends in \"_test\", not \"\(name)\""
            }
        }
    }

    /// Reads DATABASE_HOST, DATABASE_PORT, DATABASE_USERNAME,
    /// DATABASE_PASSWORD and DATABASE_NAME.
    ///
    /// In the testing environment the database name must end in "_test", so
    /// tests can never touch a development or production database.
    public static func fromEnvironment(_ environment: Environment) throws -> DatabaseSettings {
        let database = Environment.get("DATABASE_NAME") ?? "unhinged"
        if environment == .testing && !database.hasSuffix("_test") {
            throw ConfigurationError.notATestDatabase(database)
        }
        guard let password = Environment.get("DATABASE_PASSWORD"), !password.isEmpty else {
            throw ConfigurationError.missing("DATABASE_PASSWORD")
        }
        var port = SQLPostgresConfiguration.ianaPortNumber
        if let value = Environment.get("DATABASE_PORT") {
            guard let parsed = Int(value) else { throw ConfigurationError.invalid("DATABASE_PORT") }
            port = parsed
        }
        return DatabaseSettings(
            hostname: Environment.get("DATABASE_HOST") ?? "localhost",
            port: port,
            username: Environment.get("DATABASE_USERNAME") ?? "unhinged",
            password: password,
            database: database)
    }

    var postgresConfiguration: SQLPostgresConfiguration {
        get throws {
            var configuration = SQLPostgresConfiguration(
                hostname: hostname, port: port, username: username, password: password,
                database: database, tls: .prefer(try .init(configuration: .clientDefault)))
            configuration.searchPath = searchPath
            return configuration
        }
    }
}
