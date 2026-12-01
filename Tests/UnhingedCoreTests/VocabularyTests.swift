import Foundation
import XCTest

@testable import UnhingedCore

final class VocabularyTests: XCTestCase {
    func testTypedIDEncodesAsPlainUUIDString() throws {
        let uuid = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        let data = try Samples.encode([UserID(uuid)])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "[\"\(uuid.uuidString)\"]")
        XCTAssertEqual(try JSONDecoder().decode([UserID].self, from: data), [UserID(uuid)])
    }

    func testActivityKindRawValuesAreStable() {
        XCTAssertEqual(ActivityKind.alpineTouring.rawValue, "alpine_touring")
        XCTAssertEqual(ActivityKind.iceClimbing.rawValue, "ice_climbing")
        XCTAssertEqual(ActivityKind.trailRunning.rawValue, "trail_running")
        XCTAssertEqual(ActivityKind.canyoning.rawValue, "canyoning")
    }

    func testExperienceLevelsAreOrdered() {
        XCTAssertEqual(
            ExperienceLevel.allCases.shuffled().sorted(),
            [.beginner, .intermediate, .advanced, .expert])
        XCTAssertTrue(ExperienceLevel.beginner < .expert)
    }

    func testCountryCodeAcceptsTwoAsciiLettersAndUppercases() {
        XCTAssertEqual(CountryCode("ch")?.rawValue, "CH")
        XCTAssertEqual(CountryCode("De")?.rawValue, "DE")
    }

    func testCountryCodeRejectsInvalidFormats() {
        // "ß" uppercases to "SS"; it must be rejected before uppercasing.
        for input in ["", "C", "CHE", "C1", "ß", "ÄB", " CH", "C H", "🇨🇭"] {
            XCTAssertNil(CountryCode(input), "accepted \(input.debugDescription)")
        }
    }

    func testDecodingInvalidCountryCodeThrows() {
        let data = Data("[\"CHE\"]".utf8)
        XCTAssertThrowsError(try JSONDecoder().decode([CountryCode].self, from: data))
    }

    func testRegionCellIDRejectsEmptyLongAndNonAscii() {
        XCTAssertNotNil(RegionCellID("ch-5km-1-2"))
        XCTAssertNil(RegionCellID(""))
        XCTAssertNil(RegionCellID("a b"))
        XCTAssertNil(RegionCellID("zürich"))
        XCTAssertNil(RegionCellID(String(repeating: "a", count: RegionCellID.maxLength + 1)))
    }

    func testDatesRoundTripAsISO8601() throws {
        let data = try Samples.encode(Samples.message)
        XCTAssertTrue(
            String(decoding: data, as: UTF8.self).contains("\"sentAt\":\"2027-01-15T08:00:00Z\""))
        let decoded = try UnhingedJSON.makeDecoder().decode(ChatMessage.self, from: data)
        XCTAssertEqual(decoded, Samples.message)
    }
}
