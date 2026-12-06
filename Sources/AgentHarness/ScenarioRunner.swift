import Foundation
import UnhingedCore

/// How one scenario ended.
enum Outcome: String, Sendable {
    case pass
    case fail
    /// Could not be decided in this environment (e.g. the oracle was ambiguous);
    /// not a failure.
    case skip
}

/// The result of one scenario, with a short reason for the log.
struct ScenarioResult: Sendable {
    let id: ScenarioID
    let outcome: Outcome
    let detail: String
}

/// Runs the scenario table (P1–P4, N1–N5, V1) against a live **test** backend
/// and checks each outcome against the reference oracle (exposé Appendix H).
///
/// It drives the control plane for a deterministic run: reset before each
/// scenario, a fixed region seed, and a fixed clock. It composes behaviour from
/// `Agent` (step 33), so it never pokes the API directly. This is what the CI
/// harness job runs against a backend started with PostGIS; it cannot run
/// without one. The pure parts it builds on (oracle, scenario table) are
/// unit-tested on their own.
struct ScenarioRunner {
    /// An unauthenticated client; agents get their own via `authenticated(as:)`.
    let base: APIClient
    let seed: UInt64
    let clock: Date
    /// The cell edge the server uses (c_min), which the oracle needs. Kept in
    /// step with `RegionKit.minimumCellEdgeKm`.
    let cellEdgeMetres = 5_000

    init(
        base: APIClient, seed: UInt64 = 1, clock: Date = Date(timeIntervalSince1970: 1_767_225_600)
    ) {
        self.base = base
        self.seed = seed
        self.clock = clock
    }

    /// Runs every scenario in table order.
    func runAll() async -> [ScenarioResult] {
        var results: [ScenarioResult] = []
        for scenario in Scenarios.all {
            results.append(await run(scenario))
        }
        return results
    }

    /// Runs one scenario from a clean, seeded, fixed-clock state.
    func run(_ scenario: Scenario) async -> ScenarioResult {
        do {
            try await base.reset()
            try await base.setSeed(seed)
            try await base.setClock(clock)
            switch scenario.expectation {
            case .discoversJoinsAndChats: return try await discoverJoinChat(scenario)
            case .chatRevokedOnLeave: return try await chatRevokedOnLeave(scenario)
            case .foundWideNotNarrow(let wide, let narrow):
                return try await foundWideNotNarrow(scenario, wide: wide, narrow: narrow)
            case .blockedIsInvisible: return try await blockedInvisible(scenario)
            case .foreignNotDiscovered: return try await foreignNotDiscovered(scenario)
            case .underageRefused: return try await underageRefused(scenario)
            case .restrictedTitleRejected: return try await restrictedTitleRejected(scenario)
            case .nonMemberChatForbidden: return try await nonMemberChatForbidden(scenario)
            case .noCoordinatesStableRegion: return try await stableRegion(scenario)
            }
        } catch {
            return result(scenario, .fail, "error: \(error)")
        }
    }

    // MARK: Scenarios

    /// P1 / P2: B discovers A, joins, reads and writes the chat.
    private func discoverJoinChat(_ scenario: Scenario) async throws -> ScenarioResult {
        // P2 places B ~1 km away (a different cell is likely under the per-user
        // grid shift, but not guaranteed; discovery is what the scenario asserts).
        let separation = scenario.id == .p2 ? 1_000.0 : 3_000.0
        let hostUser = Self.cityUser("agent-a", at: Self.zurich)
        let seekUser = Self.cityUser(
            "agent-b", at: Self.offset(Self.zurich, metresNorth: separation))

        let verdict = Oracle.verdict(
            from: hostUser, to: seekUser, reachMetres: 50_000, cellEdgeMetres: cellEdgeMetres)
        guard verdict == .discoverable else {
            return result(scenario, .skip, "oracle not decisive: \(verdict)")
        }

        let host = try await Agent.onboard(hostUser, using: base)
        let activity = try await host.host(Sample.activity())
        let seeker = try await Agent.onboard(seekUser, using: base)

        let found = try await seeker.discover(reachMetres: 50_000)
        guard found.contains(where: { $0.id == activity.activity.id }) else {
            return result(scenario, .fail, "B did not discover A's activity")
        }
        _ = try await seeker.join(activity.activity.id)
        let posted = try await seeker.say("See you there!", in: activity.activity.id)
        let page = try await seeker.chat(in: activity.activity.id)
        guard page.contains(where: { $0.id == posted.id }) else {
            return result(scenario, .fail, "B could not read the chat")
        }
        return result(scenario, .pass, "discovered, joined, chatted")
    }

    /// P3: leaving the activity ends chat access immediately.
    private func chatRevokedOnLeave(_ scenario: Scenario) async throws -> ScenarioResult {
        let host = try await Agent.onboard(Self.cityUser("agent-a", at: Self.zurich), using: base)
        let activity = try await host.host(Sample.activity())
        let seeker = try await Agent.onboard(
            Self.cityUser("agent-b", at: Self.offset(Self.zurich, metresNorth: 3_000)), using: base)
        _ = try await seeker.join(activity.activity.id)
        _ = try await seeker.chat(in: activity.activity.id)
        try await seeker.leave(activity.activity.id)

        let forbidden = await status(403) { _ = try await seeker.chat(in: activity.activity.id) }
        return forbidden
            ? result(scenario, .pass, "chat 403 after leaving")
            : result(scenario, .fail, "chat still readable after leaving")
    }

    /// P4: found at a wide reach, gone at a narrow reach well below the gap.
    private func foundWideNotNarrow(_ scenario: Scenario, wide: Int, narrow: Int) async throws
        -> ScenarioResult
    {
        // 35 km apart: discoverable at 50 km, and clearly outside the jitter band
        // at 5 km (35 km − cell slack > 5 km · 1.2), so the oracle is decisive.
        let hostUser = Self.cityUser("agent-a", at: Self.zurich)
        let seekUser = Self.cityUser("agent-b", at: Self.offset(Self.zurich, metresNorth: 35_000))
        let wideVerdict = Oracle.verdict(
            from: hostUser, to: seekUser, reachMetres: wide, cellEdgeMetres: cellEdgeMetres)
        let narrowVerdict = Oracle.verdict(
            from: hostUser, to: seekUser, reachMetres: narrow, cellEdgeMetres: cellEdgeMetres)
        guard wideVerdict == .discoverable, narrowVerdict == .notDiscoverable else {
            return result(
                scenario, .skip,
                "oracle not decisive (wide \(wideVerdict), narrow \(narrowVerdict))")
        }

        let host = try await Agent.onboard(hostUser, using: base)
        let activity = try await host.host(Sample.activity())
        let seeker = try await Agent.onboard(seekUser, using: base)

        let id = activity.activity.id
        let atWide = try await seeker.discover(reachMetres: wide)
        let atNarrow = try await seeker.discover(reachMetres: narrow)
        guard atWide.contains(where: { $0.id == id }) else {
            return result(scenario, .fail, "not found at \(wide) m")
        }
        guard !atNarrow.contains(where: { $0.id == id }) else {
            return result(scenario, .fail, "still found at \(narrow) m")
        }
        return result(scenario, .pass, "found at \(wide) m, not at \(narrow) m")
    }

    /// N1: a blocked pair cannot see or join each other; chat is 403.
    private func blockedInvisible(_ scenario: Scenario) async throws -> ScenarioResult {
        let host = try await Agent.onboard(Self.cityUser("agent-a", at: Self.zurich), using: base)
        let activity = try await host.host(Sample.activity())
        let seeker = try await Agent.onboard(
            Self.cityUser("agent-b", at: Self.offset(Self.zurich, metresNorth: 2_000)), using: base)

        // Symmetric block.
        try await host.block(seeker.userID)
        try await seeker.block(host.userID)

        let found = try await seeker.discover(reachMetres: 50_000)
        let invisible = !found.contains { $0.id == activity.activity.id }
        let joinForbidden = await status(403) { _ = try await seeker.join(activity.activity.id) }
        guard invisible else { return result(scenario, .fail, "blocked activity still visible") }
        guard joinForbidden else { return result(scenario, .fail, "join not 403 for blocked user") }
        return result(scenario, .pass, "invisible and join 403")
    }

    /// N2: a target ~300 km away in another country is not discovered.
    private func foreignNotDiscovered(_ scenario: Scenario) async throws -> ScenarioResult {
        let hostUser = Self.cityUser("agent-a", at: Self.zurich)
        let seekUser = Self.cityUser("agent-b", at: Self.munich, country: "DE")
        let maxReach = 100_000  // R_max (RegionKit.Reach.maximumMetres)
        let verdict = Oracle.verdict(
            from: hostUser, to: seekUser, reachMetres: maxReach, cellEdgeMetres: cellEdgeMetres)
        guard verdict == .notDiscoverable else {
            return result(scenario, .skip, "oracle not decisive: \(verdict)")
        }

        let host = try await Agent.onboard(hostUser, using: base)
        let activity = try await host.host(Sample.activity())
        let seeker = try await Agent.onboard(seekUser, using: base)

        let found = try await seeker.discover(reachMetres: maxReach)
        return found.contains { $0.id == activity.activity.id }
            ? result(scenario, .fail, "foreign activity discovered")
            : result(scenario, .pass, "not discovered across the border")
    }

    /// N3: signing up under 18 is refused.
    private func underageRefused(_ scenario: Scenario) async throws -> ScenarioResult {
        let underage = CalendarDate(year: 2015, month: 1, day: 1)!
        let refused = await status(403) {
            _ = try await base.signIn(subject: "agent-kid", birthDate: underage)
        }
        return refused
            ? result(scenario, .pass, "underage sign-up 403")
            : result(scenario, .fail, "underage sign-up not refused")
    }

    /// N4: an activity title with a restricted term is rejected (422).
    private func restrictedTitleRejected(_ scenario: Scenario) async throws -> ScenarioResult {
        let host = try await Agent.onboard(Self.cityUser("agent-a", at: Self.zurich), using: base)
        // "heroin" is an exact term in config/restricted-terms/ch-en.json.
        var bad = Sample.activity()
        bad.title = "Heroin meetup"
        let rejected = await status(422) { _ = try await host.host(bad) }
        return rejected
            ? result(scenario, .pass, "restricted title 422")
            : result(scenario, .fail, "restricted title not rejected")
    }

    /// N5: a non-member who guesses the activity ID gets 403 on the chat (IDOR).
    private func nonMemberChatForbidden(_ scenario: Scenario) async throws -> ScenarioResult {
        let host = try await Agent.onboard(Self.cityUser("agent-a", at: Self.zurich), using: base)
        let activity = try await host.host(Sample.activity())
        let seeker = try await Agent.onboard(
            Self.cityUser("agent-b", at: Self.offset(Self.zurich, metresNorth: 2_000)), using: base)
        // seeker is signed in but never joined.
        let forbidden = await status(403) { _ = try await seeker.chat(in: activity.activity.id) }
        return forbidden
            ? result(scenario, .pass, "non-member chat 403")
            : result(scenario, .fail, "non-member could read the chat")
    }

    /// V1: the region is stable across repeated requests, and the server returns
    /// region cells, not coordinates. (The field allow-list tests in `AppTests`
    /// prove no response type can carry a coordinate outside a meeting point;
    /// here the harness checks the run-time stability property.)
    private func stableRegion(_ scenario: Scenario) async throws -> ScenarioResult {
        let host = try await Agent.onboard(Self.cityUser("agent-a", at: Self.zurich), using: base)
        let activity = try await host.host(Sample.activity())
        let seekUser = Self.cityUser("agent-b", at: Self.offset(Self.zurich, metresNorth: 3_000))
        let seeker = try await Agent.onboard(seekUser, using: base)

        // Repeating the position gives the same cell (sticky release).
        let again = try await seeker.refreshRegion()
        guard again == seeker.homeCell else {
            return result(scenario, .fail, "region changed on a repeat position")
        }
        // Repeating discovery gives A's activity the same region both times.
        let first = try await seeker.discover(reachMetres: 50_000)
        let second = try await seeker.discover(reachMetres: 50_000)
        func region(_ list: [ActivitySummary]) -> RegionCellID? {
            list.first { $0.id == activity.activity.id }?.region
        }
        guard let r1 = region(first), let r2 = region(second), r1 == r2 else {
            return result(scenario, .fail, "activity region not stable across requests")
        }
        return result(scenario, .pass, "region stable on repeat")
    }

    // MARK: Helpers

    private func result(_ scenario: Scenario, _ outcome: Outcome, _ detail: String)
        -> ScenarioResult
    {
        ScenarioResult(id: scenario.id, outcome: outcome, detail: detail)
    }

    /// Runs `op` and reports whether it threw `APIError` with `expected` status.
    private func status(_ expected: UInt, _ op: () async throws -> Void) async -> Bool {
        do {
            try await op()
            return false
        } catch let error as APIError {
            return error.status == expected
        } catch {
            return false
        }
    }

    // MARK: Fixtures

    static let zurich = (latitude: 47.3769, longitude: 8.5417)
    static let munich = (latitude: 48.1351, longitude: 11.5820)

    /// Move `metresNorth` from a position (longitude is left unchanged).
    static func offset(_ base: (latitude: Double, longitude: Double), metresNorth: Double)
        -> (latitude: Double, longitude: Double)
    {
        (base.latitude + metresNorth / 111_000.0, base.longitude)
    }

    /// A synthetic user at an exact position, for spatial scenarios that cannot
    /// rely on the random population.
    static func cityUser(
        _ subject: String, at position: (latitude: Double, longitude: Double),
        country: String = "CH"
    ) -> SyntheticUser {
        SyntheticUser(
            subject: subject,
            birthDate: CalendarDate(year: 1990, month: 1, day: 1)!,
            home: PositionUpdate(latitude: position.latitude, longitude: position.longitude),
            profile: ProfileUpdate(
                displayName: "Agent \(subject)",
                skills: [ActivitySkill(kind: .climbing, level: .intermediate)],
                countries: [CountryCode(country)!]))
    }
}
