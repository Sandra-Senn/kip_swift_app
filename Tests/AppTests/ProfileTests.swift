import Fluent
import UnhingedCore
import XCTVapor

@testable import App

/// Step 15: your own profile (`PUT /me/profile`) and account deletion
/// (`DELETE /me`), which removes profile, activities, memberships, chat
/// messages and sessions (nDSG, exposé appendix D).
///
/// Profile routes act on the signed-in user and take no user ID, so there is
/// no ID another user could guess (N5).
final class ProfileTests: XCTestCase {
    private let adult = CalendarDate(year: 1990, month: 6, day: 15)!

    private let alex = ProfileUpdate(
        displayName: "  Alex  ",
        skills: [
            ActivitySkill(kind: .canyoning, level: .advanced),
            ActivitySkill(kind: .other, otherName: "Highlining", level: .beginner),
        ],
        countries: [CountryCode("CH")!, CountryCode("IT")!])

    // MARK: Helpers

    /// Signs in through the test-only provider and returns the session.
    private func signIn(_ app: Application, _ subject: String) async throws -> AuthSession {
        struct Body: Encodable {
            let subject: String
            let birthDate: CalendarDate
        }
        let response = try await send(
            app, .POST, "_test/auth/sign-in", json: Body(subject: subject, birthDate: adult))
        XCTAssertEqual(response.status, .ok)
        return try decode(AuthSession.self, response)
    }

    private func send(
        _ app: Application, _ method: HTTPMethod, _ path: String, token: String? = nil,
        json: (some Encodable)? = String?.none
    ) async throws -> XCTHTTPResponse {
        var headers = HTTPHeaders()
        if let token { headers.bearerAuthorization = BearerAuthorization(token: token) }
        var body: ByteBuffer?
        if let json {
            headers.contentType = .json
            body = ByteBuffer(data: try UnhingedJSON.makeEncoder().encode(json))
        }
        return try await app.testable().sendRequest(method, path, headers: headers, body: body)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ response: XCTHTTPResponse) throws -> T {
        try UnhingedJSON.makeDecoder().decode(T.self, from: Data(buffer: response.body))
    }

    private func me(_ app: Application, _ token: String) async throws -> User {
        let response = try await send(app, .GET, "me", token: token)
        XCTAssertEqual(response.status, .ok)
        return try decode(User.self, response)
    }

    // MARK: Without a session

    func testProfileRoutesNeedASession() async throws {
        try await withTestApp { app in
            for token in [nil, "nonsense"] {
                let save = try await send(app, .PUT, "me/profile", token: token, json: alex)
                XCTAssertEqual(save.status, .unauthorized)
                let delete = try await send(app, .DELETE, "me", token: token)
                XCTAssertEqual(delete.status, .unauthorized)
            }
            let users = try await UserModel.query(on: app.db).count()
            XCTAssertEqual(users, 0)
        }
    }

    // MARK: Create and update

    func testFirstSaveCreatesTheProfile() async throws {
        try await withTestApp { app in
            let session = try await signIn(app, "alex")
            XCTAssertNil(session.user.profile)

            let response = try await send(
                app, .PUT, "me/profile", token: session.token, json: alex)
            XCTAssertEqual(response.status, .ok)
            let profile = try decode(Profile.self, response)
            XCTAssertEqual(profile.userID, session.user.id)
            XCTAssertEqual(profile.displayName, "Alex", "trimmed")
            XCTAssertEqual(Set(profile.skills), Set(alex.skills))
            XCTAssertEqual(profile.countries, alex.countries)
            XCTAssertNil(profile.homeRegion)

            let stored = try await me(app, session.token).profile
            XCTAssertEqual(stored, profile)
        }
    }

    func testSaveReplacesSkillsAndCountries() async throws {
        try await withTestApp { app in
            let session = try await signIn(app, "alex")
            _ = try await send(app, .PUT, "me/profile", token: session.token, json: alex)

            let changed = ProfileUpdate(
                displayName: "Alex R.",
                skills: [ActivitySkill(kind: .freediving, level: .intermediate)],
                countries: [])
            let response = try await send(
                app, .PUT, "me/profile", token: session.token, json: changed)
            XCTAssertEqual(response.status, .ok)

            let stored = try await me(app, session.token).profile
            let profile = try XCTUnwrap(stored)
            XCTAssertEqual(profile.displayName, "Alex R.")
            XCTAssertEqual(profile.skills, changed.skills)
            XCTAssertEqual(profile.countries, [])
            let skillRows = try await UserSkillModel.query(on: app.db).count()
            XCTAssertEqual(skillRows, 1, "old skills are removed")
        }
    }

    /// The home region comes from the region mechanism, never from the
    /// profile request, so saving a profile leaves it as it is.
    func testSavingKeepsTheHomeRegion() async throws {
        try await withTestApp { app in
            let session = try await signIn(app, "alex")
            let found = try await UserModel.find(session.user.id.rawValue, on: app.db)
            let user = try XCTUnwrap(found)
            user.homeCell = "g1:lv95:5000:0:0:1:2"
            try await user.save(on: app.db)

            let response = try await send(
                app, .PUT, "me/profile", token: session.token, json: alex)
            XCTAssertEqual(
                try decode(Profile.self, response).homeRegion,
                RegionCellID("g1:lv95:5000:0:0:1:2"))
        }
    }

    /// Every field error comes back at once, and nothing is stored.
    func testInvalidProfileIs422WithEveryFieldError() async throws {
        try await withTestApp { app in
            let session = try await signIn(app, "alex")
            let invalid = ProfileUpdate(
                displayName: "   ",
                skills: [
                    ActivitySkill(kind: .canyoning, level: .advanced),
                    ActivitySkill(kind: .canyoning, level: .beginner),
                ],
                countries: [CountryCode("CH")!, CountryCode("CH")!])

            let response = try await send(
                app, .PUT, "me/profile", token: session.token, json: invalid)
            XCTAssertEqual(response.status, .unprocessableEntity)
            let body = try decode(ValidationErrorResponse.self, response)
            XCTAssertTrue(body.error)
            XCTAssertEqual(
                Set(body.errors.map(\.field)), ["displayName", "skills", "countries"])
            XCTAssertEqual(
                try FieldAllowList.violations(
                    in: Data(buffer: response.body), for: ValidationErrorResponse.self), [])

            let stored = try await me(app, session.token).profile
            XCTAssertNil(stored)
            let skillRows = try await UserSkillModel.query(on: app.db).count()
            XCTAssertEqual(skillRows, 0)
        }
    }

    func testProfileResponseHasOnlyAllowListedFields() async throws {
        try await withTestApp { app in
            let session = try await signIn(app, "alex")
            let response = try await send(
                app, .PUT, "me/profile", token: session.token, json: alex)
            XCTAssertEqual(
                try FieldAllowList.violations(in: Data(buffer: response.body), for: Profile.self),
                [])
        }
    }

    func testSavingChangesOnlyYourOwnProfile() async throws {
        try await withTestApp { app in
            let alexSession = try await signIn(app, "alex")
            let samSession = try await signIn(app, "sam")
            _ = try await send(app, .PUT, "me/profile", token: alexSession.token, json: alex)

            let samProfile = try await me(app, samSession.token).profile
            XCTAssertNil(samProfile)
            let samSkills = try await UserSkillModel.query(on: app.db)
                .filter(\.$user.$id == samSession.user.id.rawValue).count()
            XCTAssertEqual(samSkills, 0)
        }
    }

    // MARK: Account deletion

    /// Alex organises one activity that Sam joined and wrote in, and joined
    /// Sam's activity and wrote and reviewed there. After Alex deletes the
    /// account nothing of Alex is left, including Sam's messages in Alex's
    /// activity, while Sam's account and activity stay.
    func testDeletingTheAccountRemovesEverythingOfIt() async throws {
        try await withTestApp { app in
            let db = app.db
            let alexSession = try await signIn(app, "alex")
            let secondAlexSession = try await signIn(app, "alex")
            let samSession = try await signIn(app, "sam")
            let alexID = alexSession.user.id.rawValue
            let samID = samSession.user.id.rawValue
            _ = try await send(app, .PUT, "me/profile", token: alexSession.token, json: alex)

            let alexActivity = try await makeActivity(db, organiser: alexID)
            try await ActivityMemberModel(activityID: alexActivity, userID: samID).save(on: db)
            _ = try await post(db, by: samID, in: alexActivity)

            let samActivity = try await makeActivity(db, organiser: samID)
            try await ActivityMemberModel(activityID: samActivity, userID: alexID).save(on: db)
            let samMessage = try await post(db, by: samID, in: samActivity)
            _ = try await post(db, by: alexID, in: samActivity)
            try await MessageReviewModel(messageID: samMessage, reviewerID: alexID, decision: .keep)
                .save(on: db)

            let response = try await send(app, .DELETE, "me", token: alexSession.token)
            XCTAssertEqual(response.status, .noContent)

            // Every session of the account ends, not only the one used.
            for token in [alexSession.token, secondAlexSession.token] {
                let status = try await send(app, .GET, "me", token: token).status
                XCTAssertEqual(status, .unauthorized)
            }

            let left: [String: Int] = [
                "users": try await UserModel.query(on: db).filter(\.$id == alexID).count(),
                "user_skills": try await UserSkillModel.query(on: db)
                    .filter(\.$user.$id == alexID).count(),
                "user_identities": try await UserIdentityModel.query(on: db)
                    .filter(\.$user.$id == alexID).count(),
                "sessions": try await SessionModel.query(on: db)
                    .filter(\.$user.$id == alexID).count(),
                "activities": try await ActivityModel.query(on: db)
                    .filter(\.$id == alexActivity).count(),
                "activity_members": try await ActivityMemberModel.query(on: db)
                    .group(.or) {
                        $0.filter(\.$user.$id == alexID).filter(\.$activity.$id == alexActivity)
                    }
                    .count(),
                "chat_messages": try await ChatMessageModel.query(on: db)
                    .group(.or) {
                        $0.filter(\.$author.$id == alexID).filter(\.$activity.$id == alexActivity)
                    }
                    .count(),
                "message_reviews": try await MessageReviewModel.query(on: db)
                    .filter(\.$reviewer.$id == alexID).count(),
            ]
            XCTAssertEqual(left.filter { $0.value != 0 }, [:], "rows of the deleted account")

            // Sam keeps the account, the activity and the message there.
            let samNow = try await me(app, samSession.token)
            XCTAssertEqual(samNow.id, samSession.user.id)
            let samActivityLeft = try await ActivityModel.find(samActivity, on: db)
            XCTAssertNotNil(samActivityLeft)
            let samMessageLeft = try await ChatMessageModel.find(samMessage, on: db)
            XCTAssertNotNil(samMessageLeft)
        }
    }

    /// Signing in again after deletion starts a new, empty account.
    func testSigningInAfterDeletionStartsAFreshAccount() async throws {
        try await withTestApp { app in
            let before = try await signIn(app, "alex")
            _ = try await send(app, .PUT, "me/profile", token: before.token, json: alex)
            _ = try await send(app, .DELETE, "me", token: before.token)

            let after = try await signIn(app, "alex")
            XCTAssertNotEqual(after.user.id, before.user.id)
            XCTAssertNil(after.user.profile)
        }
    }

    // MARK: Fixtures

    private func makeActivity(_ db: any Database, organiser: UUID) async throws -> UUID {
        let activity = ActivityModel(
            organiserID: organiser,
            activity: NewActivity(
                kind: .canyoning, otherName: nil, title: "Saxetbach canyoning",
                description: "Full day.", requiredLevel: .intermediate,
                startsAt: Date().addingTimeInterval(86_400),
                meetingPoint: MeetingPoint(latitude: 46.6863, longitude: 7.8632, label: "Car park")),
            regionCell: RegionCellID("g1:lv95:5000:0:0:1:2")!)
        try await activity.save(on: db)
        return try activity.requireID()
    }

    private func post(_ db: any Database, by author: UUID, in activity: UUID) async throws -> UUID {
        let message = ChatMessageModel(
            activityID: activity, authorID: author, message: NewChatMessage(body: "Hi"), flag: nil)
        try await message.save(on: db)
        return try message.requireID()
    }
}
