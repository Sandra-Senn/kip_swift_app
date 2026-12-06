import Foundation
import UnhingedCore

/// A small, seedable PRNG (Vigna's SplitMix64), so a seed gives the exact
/// same synthetic population every run (exposé Appendix H: fixed seed and a
/// datasheet). Not cryptographic; it only has to be reproducible.
///
/// It is independent of the server's own seeded generator (step 32): this
/// one builds the population, the server's draws the region noise.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// One synthetic member of the test population: everything the harness needs
/// to drive the account through sign-in, profile and position. No real
/// person is involved; see `docs/datasheet.md`.
struct SyntheticUser: Equatable, Sendable {
    /// The test sign-in subject, e.g. `pop-0001`. Stable across runs.
    let subject: String
    /// Self-declared birth date (18+ gate). In 1950…2004, so every account
    /// stays well over 18 regardless of the year the harness runs in.
    let birthDate: CalendarDate
    /// The transient position reported to `PUT /me/position`. The server
    /// turns it into a region cell and forgets the coordinates.
    let home: PositionUpdate
    /// The profile posted to `PUT /me/profile`.
    let profile: ProfileUpdate
}

/// Generates a deterministic synthetic population from a seed, for the agent
/// harness. The same seed and size always produce the identical list, so a
/// scenario (step 35) is reproducible and the datasheet describes exactly
/// one population.
///
/// The generator is pure: it reads no clock, environment or network. Birth
/// dates use an absolute year window (not "age today"), so the population
/// does not drift as time passes.
enum Population {
    /// Switzerland's bounding box (WGS84), the rectangle positions are drawn
    /// from. It is a box, not the national border, so a few points fall in
    /// neighbouring countries — acceptable for a synthetic population and
    /// noted in the datasheet.
    static let minLatitude = 45.818
    static let maxLatitude = 47.808
    static let minLongitude = 5.956
    static let maxLongitude = 10.492

    /// The real activity kinds (everything except `.other`, which would need
    /// a free-text name the filter scans). Skills are drawn from these.
    static let skillKinds: [ActivityKind] = ActivityKind.allCases.filter { $0 != .other }

    /// Neighbouring country codes sometimes added next to `CH`.
    static let neighbours = ["FR", "IT", "DE", "AT"].map { CountryCode($0)! }
    static let homeCountry = CountryCode("CH")!

    /// A population of `count` users for `seed`, deterministic in both.
    static func make(count: Int, seed: UInt64) -> [SyntheticUser] {
        var rng = SeededGenerator(seed: seed)
        return (0..<count).map { index in user(index: index, rng: &rng) }
    }

    private static func user(index: Int, rng: inout SeededGenerator) -> SyntheticUser {
        let subject = String(format: "pop-%04d", index)

        // Birth date in an absolute window; day capped at 28 so every
        // (year, month, day) is a real date without month-length logic.
        let year = Int.random(in: 1950...2004, using: &rng)
        let month = Int.random(in: 1...12, using: &rng)
        let day = Int.random(in: 1...28, using: &rng)
        let birthDate = CalendarDate(year: year, month: month, day: day)!

        let latitude =
            (Double.random(in: minLatitude...maxLatitude, using: &rng) * 1e5)
            .rounded() / 1e5
        let longitude =
            (Double.random(in: minLongitude...maxLongitude, using: &rng) * 1e5)
            .rounded() / 1e5
        let home = PositionUpdate(latitude: latitude, longitude: longitude)

        // One to three distinct skills, drawn without replacement.
        var pool = skillKinds
        let skillCount = min(Int.random(in: 1...3, using: &rng), pool.count)
        var skills: [ActivitySkill] = []
        for _ in 0..<skillCount {
            let pick = Int.random(in: 0..<pool.count, using: &rng)
            let kind = pool.remove(at: pick)
            let level = ExperienceLevel.allCases[
                Int.random(in: 0..<ExperienceLevel.allCases.count, using: &rng)]
            skills.append(ActivitySkill(kind: kind, level: level))
        }

        var countries = [homeCountry]
        if Bool.random(using: &rng) {
            countries.append(neighbours[Int.random(in: 0..<neighbours.count, using: &rng)])
        }

        let profile = ProfileUpdate(
            displayName: String(format: "Agent %04d", index),
            skills: skills,
            countries: countries)

        return SyntheticUser(
            subject: subject, birthDate: birthDate, home: home, profile: profile)
    }
}
