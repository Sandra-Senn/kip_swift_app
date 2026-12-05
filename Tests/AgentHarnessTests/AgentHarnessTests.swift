import UnhingedCore
import XCTest

@testable import AgentHarness

/// Step 33: the synthetic population generator. These tests need no server
/// (the scenario and oracle tests that do come with steps 34–35); they check
/// that the population is reproducible and that every generated account is
/// one the backend would accept.
final class AgentHarnessTests: XCTestCase {
    /// The same seed and size give the identical population every run — the
    /// property the datasheet relies on.
    func testPopulationIsReproducible() {
        let first = Population.make(count: 50, seed: 1234)
        let second = Population.make(count: 50, seed: 1234)
        XCTAssertEqual(first, second)
    }

    /// A different seed gives a different population (so the seed matters).
    func testDifferentSeedGivesDifferentPopulation() {
        let a = Population.make(count: 50, seed: 1)
        let b = Population.make(count: 50, seed: 2)
        XCTAssertNotEqual(a, b)
    }

    /// Growing the population only appends: the first N users are the same
    /// for any larger size, so a scenario can take a stable prefix.
    func testPopulationIsAPrefix() {
        let small = Population.make(count: 10, seed: 7)
        let large = Population.make(count: 40, seed: 7)
        XCTAssertEqual(Array(large.prefix(10)), small)
    }

    /// Subjects are unique and in the documented `pop-NNNN` form.
    func testSubjectsAreUniqueAndWellFormed() {
        let population = Population.make(count: 200, seed: 99)
        let subjects = population.map(\.subject)
        XCTAssertEqual(Set(subjects).count, subjects.count)
        for (index, user) in population.enumerated() {
            XCTAssertEqual(user.subject, String(format: "pop-%04d", index))
        }
    }

    /// Every generated profile passes the shared validator, so onboarding
    /// will not be rejected with a 422.
    func testEveryProfileValidates() throws {
        for user in Population.make(count: 300, seed: 5) {
            XCTAssertNoThrow(try user.profile.validated())
        }
    }

    /// Every generated position is inside the declared bounding box and
    /// passes `PositionUpdate` validation.
    func testEveryPositionIsInSwitzerlandBox() throws {
        for user in Population.make(count: 300, seed: 5) {
            XCTAssertNoThrow(try user.home.validated())
            XCTAssertTrue(
                (Population.minLatitude...Population.maxLatitude).contains(user.home.latitude))
            XCTAssertTrue(
                (Population.minLongitude...Population.maxLongitude).contains(user.home.longitude))
        }
    }

    /// Every birth date clears the 18+ gate for any plausible run date,
    /// because the year window is absolute (1950…2004).
    func testEveryoneIsAnAdult() {
        let today = CalendarDate(year: 2026, month: 12, day: 5)!
        for user in Population.make(count: 300, seed: 5) {
            XCTAssertNil(AgeGate.refusal(birthDate: user.birthDate, today: today))
        }
    }
}
