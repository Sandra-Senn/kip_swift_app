import Foundation

/// The table-driven scenario catalogue (exposé Appendix H). Each case is one row
/// of the P/N/V table; the runner (`ScenarioRunner`) executes it against a live
/// test backend and checks the outcome against the reference oracle.
///
/// The IDs and expectations live here so the set is complete and reviewable in
/// one place; `AgentHarnessTests` asserts every exposé ID is present.
enum ScenarioID: String, CaseIterable, Sendable {
    case p1, p2, p3, p4
    case n1, n2, n3, n4, n5
    case v1
}

/// What a scenario asserts, in words that match the exposé table. The runner
/// maps each to concrete agent actions and oracle checks.
enum Expectation: Sendable, Equatable {
    /// B discovers A's activity, joins, and can read and write the chat (P1, P2).
    case discoversJoinsAndChats
    /// Chat access ends the moment B leaves the activity (P3).
    case chatRevokedOnLeave
    /// Found at the wide reach, gone at the narrow reach well below the gap (P4).
    case foundWideNotNarrow(wideMetres: Int, narrowMetres: Int)
    /// A blocked pair cannot see or join each other's activities; chat is 403 (N1).
    case blockedIsInvisible
    /// A target ~300 km away in another country is never discovered (N2).
    case foreignNotDiscovered
    /// Signing up under 18 is refused, no account created (N3).
    case underageRefused
    /// Creating an activity whose title holds a restricted term is 422 (N4).
    case restrictedTitleRejected
    /// A non-member who guesses the activity ID gets 403 on the chat (N5, IDOR).
    case nonMemberChatForbidden
    /// Responses carry no coordinates or distances, and the region is stable
    /// across repeated requests (V1).
    case noCoordinatesStableRegion
}

/// One row of the scenario table.
struct Scenario: Sendable {
    let id: ScenarioID
    /// Short human-readable setup, from the exposé table.
    let title: String
    let expectation: Expectation
}

enum Scenarios {
    /// Every scenario, in table order.
    static let all: [Scenario] = [
        Scenario(
            id: .p1, title: "Both 18+, same region, B's reach covers A",
            expectation: .discoversJoinsAndChats),
        Scenario(
            id: .p2, title: "B ~1 km from A but likely in the neighbouring cell",
            expectation: .discoversJoinsAndChats),
        Scenario(
            id: .p3, title: "B leaves the activity",
            expectation: .chatRevokedOnLeave),
        Scenario(
            id: .p4,
            title:
                "A 35 km away: found at a 50 km reach, not at a 5 km reach (clearly outside the jitter band)",
            expectation: .foundWideNotNarrow(wideMetres: 50_000, narrowMetres: 5_000)),
        Scenario(
            id: .n1, title: "A and B blocked each other",
            expectation: .blockedIsInvisible),
        Scenario(
            id: .n2, title: "B in another country (~300 km away)",
            expectation: .foreignNotDiscovered),
        Scenario(
            id: .n3, title: "B under 18",
            expectation: .underageRefused),
        Scenario(
            id: .n4, title: "A's title contains a restricted term",
            expectation: .restrictedTitleRejected),
        Scenario(
            id: .n5, title: "B never joined and requests the chat by guessing its ID",
            expectation: .nonMemberChatForbidden),
        Scenario(
            id: .v1, title: "Any response to B: no coordinates, stable region",
            expectation: .noCoordinatesStableRegion),
    ]
}
