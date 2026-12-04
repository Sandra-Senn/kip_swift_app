import Foundation
import XCTest

@testable import UnhingedCore

/// Birth dates and the 18+ gate (exposé MVP item 4).
final class AuthTests: XCTestCase {
    private func date(_ string: String) -> CalendarDate { CalendarDate(string)! }

    func testCalendarDateParsesOnlyValidDays() {
        XCTAssertEqual(CalendarDate("2000-02-29"), CalendarDate(year: 2000, month: 2, day: 29))
        for invalid in [
            "2001-02-29", "1900-02-29", "2000-13-01", "2000-00-10", "2000-04-31", "2000-1-01",
            "20000-01-01", "2000-01-01T00:00:00Z", "", "2000/01/01", "２０００-01-01", "+200-01-01",
        ] {
            XCTAssertNil(CalendarDate(invalid), invalid)
        }
    }

    func testCalendarDateIsAStringInJSON() throws {
        let data = try Samples.encode([date("1990-06-05")])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"["1990-06-05"]"#)
        XCTAssertEqual(
            try JSONDecoder().decode([CalendarDate].self, from: data), [date("1990-06-05")])
        XCTAssertThrowsError(
            try JSONDecoder().decode([CalendarDate].self, from: Data(#"["1990-02-30"]"#.utf8)))
    }

    func testUTCDayOfDate() {
        // 2027-01-15T23:30:00Z
        XCTAssertEqual(
            CalendarDate(utcDayOf: Date(timeIntervalSince1970: 1_800_055_800)), date("2027-01-15"))
    }

    func testAgeTurnsOnTheBirthday() {
        let born = date("2008-12-04")
        XCTAssertEqual(born.age(on: date("2026-12-03")), 17)
        XCTAssertEqual(born.age(on: date("2026-12-04")), 18)
        XCTAssertEqual(born.age(on: date("2008-12-04")), 0)
    }

    func testLeapDayBirthdayCountsFromFirstOfMarch() {
        let born = date("2008-02-29")
        XCTAssertEqual(born.age(on: date("2026-02-28")), 17)
        XCTAssertEqual(born.age(on: date("2026-03-01")), 18)
        XCTAssertEqual(born.age(on: date("2028-02-29")), 20)
    }

    func testAgeGate() {
        let today = date("2026-12-04")
        XCTAssertEqual(AgeGate.refusal(birthDate: nil, today: today), .birthDateRequired)
        XCTAssertNil(AgeGate.refusal(birthDate: date("2008-12-04"), today: today))
        XCTAssertEqual(AgeGate.refusal(birthDate: date("2008-12-05"), today: today), .underage)
        XCTAssertEqual(AgeGate.refusal(birthDate: date("2026-12-04"), today: today), .underage)
        XCTAssertEqual(
            AgeGate.refusal(birthDate: date("2026-12-05"), today: today), .invalidBirthDate)
        XCTAssertNil(AgeGate.refusal(birthDate: date("1896-12-04"), today: today))
        XCTAssertEqual(
            AgeGate.refusal(birthDate: date("1895-12-03"), today: today), .invalidBirthDate)
    }

    func testSessionHasNoCoordinatesAndNestsTheUser() {
        XCTAssertEqual(AuthSession.allowedCoordinatePaths, [])
        XCTAssertTrue(AuthSession.allowedFieldPaths.contains("user.profile.homeRegion"))
        XCTAssertFalse(AuthSession.allowedFieldPaths.contains { $0.lowercased().contains("birth") })
    }
}
