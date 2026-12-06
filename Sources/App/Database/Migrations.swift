import Fluent
import FluentPostgresDriver

/// All migrations, in the order they run. Never reorder or edit one that has
/// been deployed; add a new migration instead.
enum AppMigrations {
    static let all: [any Migration] = [
        EnablePostGIS(),
        CreateUsers(),
        CreateUserSkills(),
        CreateActivities(),
        CreateActivityMembers(),
        CreateChatMessages(),
        CreateMessageReviews(),
        CreateUserIdentities(),
        CreateSessions(),
        AddRegionRelease(),
        AddBlocksAndModerators(),
    ]
}

/// Runs raw SQL statements one after another. Table names are unqualified,
/// so they resolve through the connection's search path.
private func run(_ statements: [String], on database: any Database) async throws {
    guard let sql = database as? any SQLDatabase else {
        throw UnsupportedDatabase()
    }
    for statement in statements {
        try await sql.raw(SQLQueryString(statement)).run()
    }
}

struct UnsupportedDatabase: Error, CustomStringConvertible {
    var description: String { "Unhinged migrations need PostgreSQL with PostGIS" }
}

/// Turns on PostGIS (needed for the meeting point geography column).
///
/// Revert leaves the extension in place: it is shared by the whole database.
struct EnablePostGIS: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await run(["CREATE EXTENSION IF NOT EXISTS postgis"], on: database)
    }

    func revert(on database: any Database) async throws {}
}

struct CreateUsers: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(UserModel.schema)
            .id()
            .field("display_name", .string)
            .field("countries", .array(of: .string), .required)
            .field("home_cell", .string)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(UserModel.schema).delete()
    }
}

struct CreateUserSkills: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(UserSkillModel.schema)
            .id()
            .field(
                "user_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("kind", .string, .required)
            .field("other_name", .string)
            .field("level", .string, .required)
            .create()
        try await run(
            [
                // Same rule as ActivitySkill validation: a name only for "other".
                """
                ALTER TABLE user_skills ADD CONSTRAINT user_skills_other_name_only_for_other
                CHECK ((kind = 'other') = (other_name IS NOT NULL))
                """,
                // Each activity once per user; "other" names compared case-insensitively.
                """
                CREATE UNIQUE INDEX user_skills_unique_activity
                ON user_skills (user_id, kind, lower(coalesce(other_name, '')))
                """,
            ], on: database)
    }

    func revert(on database: any Database) async throws {
        try await database.schema(UserSkillModel.schema).delete()
    }
}

struct CreateActivities: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ActivityModel.schema)
            .id()
            .field(
                "organiser_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("kind", .string, .required)
            .field("other_name", .string)
            .field("title", .string, .required)
            .field("description", .string, .required)
            .field("required_level", .string, .required)
            .field("starts_at", .datetime, .required)
            .field("meeting_latitude", .double, .required)
            .field("meeting_longitude", .double, .required)
            .field("meeting_label", .string, .required)
            .field("region_cell", .string, .required)
            .field("created_at", .datetime)
            .create()
        try await run(
            [
                """
                ALTER TABLE activities ADD CONSTRAINT activities_other_name_only_for_other
                CHECK ((kind = 'other') = (other_name IS NOT NULL))
                """,
                """
                ALTER TABLE activities ADD CONSTRAINT activities_meeting_point_in_range
                CHECK (meeting_latitude BETWEEN -90 AND 90
                       AND meeting_longitude BETWEEN -180 AND 180)
                """,
                // Computed from the meeting point, for "closest activities" and
                // map queries. Never written by the app.
                """
                ALTER TABLE activities ADD COLUMN meeting_location geography(Point, 4326)
                GENERATED ALWAYS AS (
                    ST_SetSRID(ST_MakePoint(meeting_longitude, meeting_latitude), 4326)::geography
                ) STORED
                """,
                "CREATE INDEX activities_meeting_location_idx ON activities USING GIST (meeting_location)",
                "CREATE INDEX activities_region_cell_idx ON activities (region_cell)",
            ], on: database)
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ActivityModel.schema).delete()
    }
}

struct CreateActivityMembers: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ActivityMemberModel.schema)
            .id()
            .field(
                "activity_id", .uuid, .required,
                .references(ActivityModel.schema, .id, onDelete: .cascade)
            )
            .field(
                "user_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("joined_at", .datetime)
            .unique(on: "activity_id", "user_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ActivityMemberModel.schema).delete()
    }
}

struct CreateChatMessages: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ChatMessageModel.schema)
            .id()
            .field(
                "activity_id", .uuid, .required,
                .references(ActivityModel.schema, .id, onDelete: .cascade)
            )
            .field(
                "author_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("body", .string, .required)
            .field("flag", .string)
            .field("sent_at", .datetime)
            .create()
        try await run(
            [
                // Chat polling reads messages of one activity after a time.
                """
                CREATE INDEX chat_messages_activity_sent_idx
                ON chat_messages (activity_id, sent_at)
                """
            ], on: database)
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ChatMessageModel.schema).delete()
    }
}

struct CreateMessageReviews: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(MessageReviewModel.schema)
            .id()
            .field(
                "message_id", .uuid, .required,
                .references(ChatMessageModel.schema, .id, onDelete: .cascade)
            )
            .field(
                "reviewer_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("decision", .string, .required)
            .field("decided_at", .datetime)
            .unique(on: "message_id", "reviewer_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(MessageReviewModel.schema).delete()
    }
}

/// Step 28: the epoch next to the user's released cell, and the region index
/// that discover looks activities up by. Neither holds a position: the
/// geohash is that of the centre of the organiser's released cell, which is
/// already stored in `region_cell`.
struct AddRegionRelease: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await run(
            [
                "ALTER TABLE users ADD COLUMN home_epoch integer",
                "ALTER TABLE activities ADD COLUMN region_geohash text",
                """
                ALTER TABLE activities ADD CONSTRAINT activities_region_geohash_format
                CHECK (region_geohash ~ '^[0-9b-hjkmnp-z]{4}$')
                """,
                "CREATE INDEX activities_region_geohash_idx ON activities (region_geohash)",
                "CREATE INDEX activities_starts_at_idx ON activities (starts_at)",
            ], on: database)
    }

    func revert(on database: any Database) async throws {
        try await run(
            [
                "DROP INDEX activities_starts_at_idx",
                "DROP INDEX activities_region_geohash_idx",
                "ALTER TABLE activities DROP COLUMN region_geohash",
                "ALTER TABLE users DROP COLUMN home_epoch",
            ], on: database)
    }
}

/// Step 30: blocks between users, and a moderator flag for the `/admin`
/// routes. Neither holds any position.
struct AddBlocksAndModerators: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(BlockModel.schema)
            .id()
            .field(
                "blocker_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field(
                "blocked_id", .uuid, .required,
                .references(UserModel.schema, .id, onDelete: .cascade)
            )
            .field("created_at", .datetime)
            .unique(on: "blocker_id", "blocked_id")
            .create()
        try await run(
            [
                """
                ALTER TABLE blocks ADD CONSTRAINT blocks_not_self
                CHECK (blocker_id <> blocked_id)
                """,
                "CREATE INDEX blocks_blocked_idx ON blocks (blocked_id)",
                "ALTER TABLE users ADD COLUMN is_moderator boolean NOT NULL DEFAULT false",
            ], on: database)
    }

    func revert(on database: any Database) async throws {
        try await run(["ALTER TABLE users DROP COLUMN is_moderator"], on: database)
        try await database.schema(BlockModel.schema).delete()
    }
}
