import Foundation
import XCTest

@testable import UnhingedCore

final class ValidationTests: XCTestCase {
    /// Runs `body` and returns the field errors it threw, or fails.
    private func errors<T>(
        _ body: () throws -> T, file: StaticString = #filePath, line: UInt = #line
    ) -> [FieldError] {
        do {
            _ = try body()
            XCTFail("expected a ValidationFailure", file: file, line: line)
        } catch let failure as ValidationFailure {
            return failure.errors
        } catch {
            XCTFail("unexpected error \(error)", file: file, line: line)
        }
        return []
    }

    // MARK: ProfileUpdate

    private func profile(
        name: String = "Alex", skills: [ActivitySkill] = Samples.skills,
        countries: [CountryCode] = Samples.countries
    ) -> ProfileUpdate {
        ProfileUpdate(displayName: name, skills: skills, countries: countries)
    }

    func testValidProfileIsTrimmed() throws {
        let result = try profile(name: "  Alex \n").validated()
        XCTAssertEqual(result.displayName, "Alex")
    }

    func testDisplayNameLengthBounds() throws {
        XCTAssertEqual(
            errors { try profile(name: "   ").validated() },
            [FieldError("displayName", .tooShort(min: 1))])
        XCTAssertNoThrow(try profile(name: String(repeating: "a", count: 40)).validated())
        XCTAssertEqual(
            errors { try profile(name: String(repeating: "a", count: 41)).validated() },
            [FieldError("displayName", .tooLong(max: 40))])
    }

    func testDisplayNameCountsCharactersNotBytes() {
        // 40 flags are 40 characters but 320 bytes.
        XCTAssertNoThrow(try profile(name: String(repeating: "🇨🇭", count: 40)).validated())
    }

    func testDisplayNameRejectsControlCharactersAndLineBreaks() {
        for name in ["Al\nex", "Al\u{0}ex", "Al\u{1B}[31mex", "Al\tex"] {
            XCTAssertEqual(
                errors { try profile(name: name).validated() },
                [FieldError("displayName", .invalidCharacters)], name.debugDescription)
        }
    }

    func testDuplicateSkillKindIsRejected() {
        let skills = [
            ActivitySkill(kind: .caving, level: .beginner),
            ActivitySkill(kind: .caving, level: .expert),
        ]
        XCTAssertEqual(
            errors { try profile(skills: skills).validated() },
            [FieldError("skills", .duplicate)])
    }

    func testDuplicateCountryIsRejected() {
        let countries = [CountryCode("CH")!, CountryCode("ch")!]
        XCTAssertEqual(
            errors { try profile(countries: countries).validated() },
            [FieldError("countries", .duplicate)])
    }

    func testTooManyCountriesIsRejected() {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
        let all = letters.flatMap { a in letters.map { CountryCode(a + $0)! } }
        let countries = Array(all.prefix(Limits.maxCountries + 1))
        XCTAssertEqual(
            errors { try profile(countries: countries).validated() },
            [FieldError("countries", .tooMany(max: Limits.maxCountries))])
        XCTAssertNoThrow(try profile(countries: Array(countries.dropLast())).validated())
    }

    func testEmptySkillsAndCountriesAreAllowed() {
        XCTAssertNoThrow(try profile(skills: [], countries: []).validated())
    }

    // MARK: NewActivity

    func testValidActivityIsTrimmedAndKeepsLineBreaks() throws {
        var input = Samples.newActivity
        input.title = "  Saxetbach canyoning "
        input.description = "Full day.\r\nWetsuits needed.\n"
        input.meetingPoint.label = " Car park "
        let result = try input.validated(now: Samples.now)
        XCTAssertEqual(result.title, "Saxetbach canyoning")
        XCTAssertEqual(result.description, "Full day.\nWetsuits needed.")
        XCTAssertEqual(result.meetingPoint.label, "Car park")
    }

    func testActivityTitleRejectsLineBreakAndShortText() {
        var input = Samples.newActivity
        input.title = "a\nb"
        XCTAssertEqual(
            errors { try input.validated(now: Samples.now) },
            [FieldError("title", .invalidCharacters)])
        input.title = "ab"
        XCTAssertEqual(
            errors { try input.validated(now: Samples.now) },
            [FieldError("title", .tooShort(min: 3))])
    }

    func testEmptyDescriptionIsAllowed() {
        var input = Samples.newActivity
        input.description = "  "
        XCTAssertNoThrow(try input.validated(now: Samples.now))
    }

    func testActivityMustStartInTheFuture() {
        var input = Samples.newActivity
        input.startsAt = Samples.now
        XCTAssertEqual(
            errors { try input.validated(now: Samples.now) },
            [FieldError("startsAt", .notInFuture)])
    }

    func testMeetingPointOutOfRangeOrNaNIsRejected() {
        let cases: [(Double, Double, [String])] = [
            (90.0001, 0, ["meetingPoint.latitude"]),
            (-90.0001, 0, ["meetingPoint.latitude"]),
            (0, 180.0001, ["meetingPoint.longitude"]),
            (.nan, .nan, ["meetingPoint.latitude", "meetingPoint.longitude"]),
            (.infinity, -.infinity, ["meetingPoint.latitude", "meetingPoint.longitude"]),
        ]
        for (lat, lon, fields) in cases {
            var input = Samples.newActivity
            input.meetingPoint.latitude = lat
            input.meetingPoint.longitude = lon
            XCTAssertEqual(
                errors { try input.validated(now: Samples.now) }.map(\.field), fields,
                "\(lat), \(lon)")
        }
        var edge = Samples.newActivity
        edge.meetingPoint = MeetingPoint(latitude: -90, longitude: 180, label: "Pole")
        XCTAssertNoThrow(try edge.validated(now: Samples.now))
    }

    func testAllActivityErrorsAreReportedTogether() {
        var input = Samples.newActivity
        input.title = ""
        input.meetingPoint.label = ""
        input.startsAt = Samples.now.addingTimeInterval(-1)
        XCTAssertEqual(
            errors { try input.validated(now: Samples.now) }.map(\.field),
            ["title", "meetingPoint.label", "startsAt"])
    }

    // MARK: Other activity kinds

    func testOtherSkillNeedsAName() {
        let skills = [ActivitySkill(kind: .other, level: .beginner)]
        XCTAssertEqual(
            errors { try profile(skills: skills).validated() },
            [FieldError("skills[0].otherName", .required)])
    }

    func testListedSkillMayNotHaveAName() {
        let skills = [ActivitySkill(kind: .caving, otherName: "Cave diving", level: .beginner)]
        XCTAssertEqual(
            errors { try profile(skills: skills).validated() },
            [FieldError("skills[0].otherName", .notAllowed)])
    }

    func testOtherSkillNameIsTrimmedAndChecked() throws {
        let ok = [ActivitySkill(kind: .other, otherName: "  Highlining ", level: .beginner)]
        XCTAssertEqual(try profile(skills: ok).validated().skills[0].otherName, "Highlining")

        let tooShort = [ActivitySkill(kind: .other, otherName: " x ", level: .beginner)]
        XCTAssertEqual(
            errors { try profile(skills: tooShort).validated() },
            [FieldError("skills[0].otherName", .tooShort(min: 2))])

        let lineBreak = [ActivitySkill(kind: .other, otherName: "High\nlining", level: .beginner)]
        XCTAssertEqual(
            errors { try profile(skills: lineBreak).validated() },
            [FieldError("skills[0].otherName", .invalidCharacters)])
    }

    func testSeveralDifferentOtherSkillsAreAllowedButNotTheSameTwice() {
        let different = [
            ActivitySkill(kind: .other, otherName: "Highlining", level: .beginner),
            ActivitySkill(kind: .other, otherName: "Slacklining", level: .expert),
        ]
        XCTAssertNoThrow(try profile(skills: different).validated())

        let same = [
            ActivitySkill(kind: .other, otherName: "Highlining", level: .beginner),
            ActivitySkill(kind: .other, otherName: " highlining", level: .expert),
        ]
        XCTAssertEqual(
            errors { try profile(skills: same).validated() }, [FieldError("skills", .duplicate)])
    }

    func testAtMostFiveOtherSkills() {
        let names = ["Aa", "Bb", "Cc", "Dd", "Ee", "Ff"]
        let skills = names.map { ActivitySkill(kind: .other, otherName: $0, level: .beginner) }
        XCTAssertEqual(
            errors { try profile(skills: skills).validated() },
            [FieldError("skills", .tooMany(max: Limits.maxOtherSkills))])
        XCTAssertNoThrow(try profile(skills: Array(skills.prefix(5))).validated())
    }

    func testOtherActivityNeedsANameAndListedOneMayNotHaveOne() throws {
        var input = Samples.newActivity
        input.kind = .other
        XCTAssertEqual(
            errors { try input.validated(now: Samples.now) },
            [FieldError("otherName", .required)])

        input.otherName = " Highlining "
        XCTAssertEqual(try input.validated(now: Samples.now).otherName, "Highlining")

        input.kind = .canyoning
        XCTAssertEqual(
            errors { try input.validated(now: Samples.now) },
            [FieldError("otherName", .notAllowed)])
    }

    // MARK: Text for the restricted-term filter

    func testProfileListsAllUserTextForTheFilter() {
        let update = profile(skills: Samples.skills)
        XCTAssertEqual(
            update.userTexts,
            [
                UserText(field: "displayName", text: "Alex"),
                UserText(field: "skills[2].otherName", text: "Highlining"),
            ])
    }

    func testActivityListsAllUserTextForTheFilter() {
        var input = Samples.newActivity
        input.kind = .other
        input.otherName = "Highlining"
        XCTAssertEqual(
            input.userTexts.map(\.field),
            ["title", "description", "meetingPoint.label", "otherName"])
    }

    /// Guards against a new String field that nobody adds to `userTexts`:
    /// every string in the encoded request must appear in the list.
    func testEveryStringInARequestIsListedForTheFilter() throws {
        var activity = Samples.newActivity
        activity.kind = .other
        activity.otherName = "Highlining"
        try assertAllStringsListed(activity, ignoring: ["kind", "requiredLevel", "startsAt"])
        try assertAllStringsListed(
            profile(skills: Samples.skills),
            ignoring: ["skills[].kind", "skills[].level", "countries[]"])
        try assertAllStringsListed(NewChatMessage(body: "Hi there"), ignoring: [])
    }

    func testPublicTextIsRejectedButChatIsOnlyFlagged() {
        XCTAssertTrue(
            profile(skills: Samples.skills).userTexts.allSatisfy { $0.onMatch == .reject })
        XCTAssertTrue(Samples.newActivity.userTexts.allSatisfy { $0.onMatch == .reject })
        XCTAssertEqual(
            NewChatMessage(body: "Hi").userTexts,
            [UserText(field: "body", text: "Hi", onMatch: .flagForRecipients)])
    }

    private func assertAllStringsListed<T: Encodable & ContainsUserText>(
        _ request: T, ignoring: Set<String>, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let data = try Samples.encode(request)
        let json = try JSONSerialization.jsonObject(with: data)
        var strings: [(path: String, value: String)] = []
        func walk(_ value: Any, _ path: String) {
            if let object = value as? [String: Any] {
                for (key, child) in object { walk(child, path.isEmpty ? key : path + "." + key) }
            } else if let array = value as? [Any] {
                for child in array { walk(child, path + "[]") }
            } else if let string = value as? String, !ignoring.contains(path) {
                strings.append((path, string))
            }
        }
        walk(json, "")
        let listed = Set(request.userTexts.map(\.text))
        for (path, value) in strings where !listed.contains(value) {
            XCTFail("\(T.self).\(path) is not in userTexts", file: file, line: line)
        }
    }

    // MARK: NewChatMessage

    func testChatMessageNormalisesLineBreaks() throws {
        let result = try NewChatMessage(body: " hi\r\nthere\r ").validated()
        XCTAssertEqual(result.body, "hi\nthere")
    }

    func testChatMessageBounds() {
        XCTAssertEqual(
            errors { try NewChatMessage(body: " \n ").validated() },
            [FieldError("body", .tooShort(min: 1))])
        XCTAssertNoThrow(try NewChatMessage(body: String(repeating: "a", count: 2000)).validated())
        XCTAssertEqual(
            errors { try NewChatMessage(body: String(repeating: "a", count: 2001)).validated() },
            [FieldError("body", .tooLong(max: 2000))])
    }

    func testChatMessageRejectsControlCharactersOtherThanNewline() {
        XCTAssertEqual(
            errors { try NewChatMessage(body: "hi\u{7}").validated() },
            [FieldError("body", .invalidCharacters)])
    }

    // MARK: PositionUpdate

    func testPositionInRangeIsAccepted() throws {
        for (latitude, longitude) in [(46.95, 7.44), (-90.0, -180.0), (90.0, 180.0), (0.0, 0.0)] {
            let position = PositionUpdate(latitude: latitude, longitude: longitude)
            XCTAssertEqual(try position.validated(), position)
        }
    }

    func testPositionOutOfRangeOrNaNIsRejected() {
        XCTAssertEqual(
            errors { try PositionUpdate(latitude: 90.5, longitude: 180.5).validated() },
            [FieldError("latitude", .outOfRange), FieldError("longitude", .outOfRange)])
        XCTAssertEqual(
            errors { try PositionUpdate(latitude: .nan, longitude: 7).validated() },
            [FieldError("latitude", .outOfRange)])
        XCTAssertEqual(
            errors { try PositionUpdate(latitude: 46, longitude: -.infinity).validated() },
            [FieldError("longitude", .outOfRange)])
    }
}
