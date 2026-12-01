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
}
