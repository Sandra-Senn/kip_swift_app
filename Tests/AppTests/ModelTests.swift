import Fluent
import FluentPostgresDriver
import UnhingedCore
import XCTVapor

@testable import App

final class ModelTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let cell = RegionCellID("ch-5km-2600-1200")!

    private func newActivity(kind: ActivityKind = .canyoning, otherName: String? = nil)
        -> NewActivity
    {
        NewActivity(
            kind: kind, otherName: otherName, title: "Saxetbach canyoning",
            description: "Full day.", requiredLevel: .intermediate,
            startsAt: now.addingTimeInterval(86_400),
            meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park"))
    }

    private func makeUser(_ db: any Database, name: String = "Alex") async throws -> UserModel {
        let user = UserModel(displayName: name, countries: ["CH"])
        try await user.save(on: db)
        return user
    }

    private func makeActivity(_ db: any Database, organiser: UserModel) async throws
        -> ActivityModel
    {
        let activity = ActivityModel(
            organiserID: try organiser.requireID(), activity: newActivity(), regionCell: cell)
        try await activity.save(on: db)
        try await ActivityMemberModel(
            activityID: try activity.requireID(), userID: try organiser.requireID()
        ).save(on: db)
        return activity
    }

    private func post(
        _ db: any Database, by author: UserModel, in activity: ActivityModel,
        flag: MessageFlag? = nil
    ) async throws -> ChatMessageModel {
        let message = ChatMessageModel(
            activityID: try activity.requireID(), authorID: try author.requireID(),
            message: NewChatMessage(body: "Hi"), flag: flag)
        try await message.save(on: db)
        return message
    }

    // MARK: Round trips

    func testProfileRoundTrip() async throws {
        try await withTestApp { app in
            let user = try await makeUser(app.db)
            let skills = [
                ActivitySkill(kind: .canyoning, level: .advanced),
                ActivitySkill(kind: .other, otherName: "Highlining", level: .beginner),
            ]
            for skill in skills {
                try await UserSkillModel(userID: try user.requireID(), skill: skill).save(
                    on: app.db)
            }

            let first = try await UserModel.query(on: app.db).with(\.$skills).first()
            let loaded = try XCTUnwrap(first)
            let profile = try XCTUnwrap(try loaded.profile(skills: loaded.skills))
            XCTAssertEqual(profile.displayName, "Alex")
            XCTAssertEqual(profile.countries, [CountryCode("CH")!])
            XCTAssertEqual(Set(profile.skills), Set(skills))
            XCTAssertNil(profile.homeRegion)
        }
    }

    func testUserWithoutDisplayNameHasNoProfileYet() throws {
        XCTAssertNil(try UserModel(id: UUID()).profile(skills: []))
    }

    func testActivityRoundTrip() async throws {
        try await withTestApp { app in
            let organiser = try await makeUser(app.db)
            let saved = try await makeActivity(app.db, organiser: organiser)

            let found = try await ActivityModel.find(saved.id, on: app.db)
            let loaded = try XCTUnwrap(found)
            let summary = try loaded.summary()
            let input = newActivity()
            XCTAssertEqual(summary.kind, input.kind)
            XCTAssertEqual(summary.title, input.title)
            XCTAssertEqual(summary.startsAt, input.startsAt)
            XCTAssertEqual(summary.meetingPoint, input.meetingPoint)
            XCTAssertEqual(summary.region, cell)
        }
    }

    func testMeetingLocationIsComputedByTheDatabase() async throws {
        try await withTestApp { app in
            let activity = try await makeActivity(app.db, organiser: try await makeUser(app.db))
            let row = try await app.sql.raw(
                """
                SELECT ST_Y(meeting_location::geometry) AS lat,
                       ST_X(meeting_location::geometry) AS lon
                FROM activities WHERE id = \(bind: try activity.requireID())
                """
            ).first()
            let lat = try XCTUnwrap(row).decode(column: "lat", as: Double.self)
            let lon = try XCTUnwrap(row).decode(column: "lon", as: Double.self)
            XCTAssertEqual(lat, 46.6863, accuracy: 1e-9)
            XCTAssertEqual(lon, 7.8632, accuracy: 1e-9)
        }
    }

    func testUnknownStoredValueThrowsInsteadOfGuessing() {
        let activity = ActivityModel(
            id: UUID(), organiserID: UUID(), activity: newActivity(), regionCell: cell)
        activity.kind = "bungee"
        XCTAssertThrowsError(try activity.summary()) { error in
            XCTAssertEqual(
                (error as? StoredValueError)?.description,
                "Invalid stored value in activities.kind: bungee")
        }
    }

    // MARK: Constraints (defence in depth behind request validation)

    func testDatabaseRejectsOtherNameOnListedActivity() async throws {
        try await withTestApp { app in
            let user = try await makeUser(app.db)
            let skill = UserSkillModel(
                userID: try user.requireID(), skill: ActivitySkill(kind: .caving, level: .beginner))
            skill.otherName = "Cave diving"
            await XCTAssertThrowsErrorAsync(try await skill.save(on: app.db))

            let other = UserSkillModel(
                userID: try user.requireID(), skill: ActivitySkill(kind: .other, level: .beginner))
            await XCTAssertThrowsErrorAsync(try await other.save(on: app.db))
        }
    }

    func testDatabaseRejectsDuplicateSkillIgnoringCase() async throws {
        try await withTestApp { app in
            let id = try await makeUser(app.db).requireID()
            try await UserSkillModel(
                userID: id,
                skill: ActivitySkill(kind: .other, otherName: "Highlining", level: .beginner)
            ).save(on: app.db)
            await XCTAssertThrowsErrorAsync(
                try await UserSkillModel(
                    userID: id,
                    skill: ActivitySkill(kind: .other, otherName: "HIGHLINING", level: .expert)
                ).save(on: app.db))
        }
    }

    func testDatabaseRejectsMeetingPointOutOfRange() async throws {
        try await withTestApp { app in
            let organiser = try await makeUser(app.db)
            var input = newActivity()
            input.meetingPoint.latitude = 91
            let activity = ActivityModel(
                organiserID: try organiser.requireID(), activity: input, regionCell: cell)
            await XCTAssertThrowsErrorAsync(try await activity.save(on: app.db))
        }
    }

    func testDatabaseRejectsJoiningTwice() async throws {
        try await withTestApp { app in
            let organiser = try await makeUser(app.db)
            let activity = try await makeActivity(app.db, organiser: organiser)
            await XCTAssertThrowsErrorAsync(
                try await ActivityMemberModel(
                    activityID: try activity.requireID(), userID: try organiser.requireID()
                ).save(on: app.db))
        }
    }

    // MARK: Account deletion (nDSG)

    func testDeletingAUserDeletesEverythingTheyCreated() async throws {
        try await withTestApp { app in
            let alex = try await makeUser(app.db, name: "Alex")
            let blake = try await makeUser(app.db, name: "Blake")
            try await UserSkillModel(
                userID: try alex.requireID(), skill: ActivitySkill(kind: .caving, level: .expert)
            ).save(on: app.db)

            // Alex's activity, which Blake joined and wrote in.
            let alexActivity = try await makeActivity(app.db, organiser: alex)
            try await ActivityMemberModel(
                activityID: try alexActivity.requireID(), userID: try blake.requireID()
            ).save(on: app.db)
            _ = try await post(app.db, by: blake, in: alexActivity)

            // Blake's activity, which Alex joined, wrote in and reviewed.
            let blakeActivity = try await makeActivity(app.db, organiser: blake)
            try await ActivityMemberModel(
                activityID: try blakeActivity.requireID(), userID: try alex.requireID()
            ).save(on: app.db)
            _ = try await post(app.db, by: alex, in: blakeActivity)
            let blakeMessage = try await post(
                app.db, by: blake, in: blakeActivity, flag: .possibleHarassment)
            try await MessageReviewModel(
                messageID: try blakeMessage.requireID(), reviewerID: try alex.requireID(),
                decision: .keep
            ).save(on: app.db)

            try await alex.delete(on: app.db)

            let alexID = try alex.requireID()
            let users = try await UserModel.query(on: app.db).count()
            let skills = try await UserSkillModel.query(on: app.db).count()
            let activities = try await ActivityModel.query(on: app.db).all()
            let alexMemberships = try await ActivityMemberModel.query(on: app.db)
                .filter(\.$user.$id == alexID).count()
            let messages = try await ChatMessageModel.query(on: app.db).all()
            let reviews = try await MessageReviewModel.query(on: app.db).count()

            XCTAssertEqual(users, 1)
            XCTAssertEqual(skills, 0)
            // Alex's activity is gone with its members and messages.
            XCTAssertEqual(activities.map(\.id), [blakeActivity.id])
            XCTAssertEqual(alexMemberships, 0)
            // Alex's message in Blake's activity is gone; Blake's message stays.
            XCTAssertEqual(messages.map(\.id), [blakeMessage.id])
            XCTAssertEqual(reviews, 0)
        }
    }

    // MARK: Chat flag visibility (ADR-0003)

    func testFlagIsShownToRecipientsButNotToTheAuthor() throws {
        let author = UUID()
        let recipient = UUID()
        let message = ChatMessageModel(
            activityID: UUID(), authorID: author, message: NewChatMessage(body: "Hi"),
            flag: .possibleHarassment)
        message.id = UUID()
        message.sentAt = now

        let forAuthor = try message.dto(for: UserID(author), decision: .report)
        XCTAssertNil(forAuthor.flag)
        XCTAssertNil(forAuthor.yourDecision)

        let forRecipient = try message.dto(for: UserID(recipient), decision: nil)
        XCTAssertEqual(forRecipient.flag, .possibleHarassment)
        XCTAssertTrue(forRecipient.needsReview)
    }
}

/// XCTAssertThrowsError for async expressions.
func XCTAssertThrowsErrorAsync<T>(
    _ expression: @autoclosure () async throws -> T, file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        _ = try await expression()
        XCTFail("expected an error", file: file, line: line)
    } catch {}
}
