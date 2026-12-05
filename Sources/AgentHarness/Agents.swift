import Foundation
import UnhingedCore

/// A scripted legitimate user of the app (exposé Appendix H, agents A and B).
///
/// An agent is one onboarded account: signed in (test sign-in), with a saved
/// profile and a released home region. Its methods are the things a real
/// member does — host an activity, discover, join, chat, block — so the
/// scenario runner (step 35) composes behaviour from them instead of poking
/// the API directly.
///
/// Agents A and B are not separate types: the two roles in a scenario are
/// just two agents, and metamorphic symmetry (swap A and B) is swapping which
/// agent plays which part.
struct Agent: Sendable {
    let identity: SyntheticUser
    let session: AuthSession
    /// A client already carrying this agent's bearer token.
    let client: APIClient
    /// The region cell the server released for this agent's home position.
    let homeCell: RegionCellID

    var userID: UserID { session.user.id }

    /// Signs in, saves the profile and reports the home position, returning a
    /// ready agent. Mirrors a real first run: account, onboarding, position.
    static func onboard(_ identity: SyntheticUser, using base: APIClient) async throws -> Agent {
        let session = try await base.signIn(
            subject: identity.subject, birthDate: identity.birthDate)
        let client = base.authenticated(as: session)
        _ = try await client.saveProfile(identity.profile)
        let release = try await client.updatePosition(identity.home)
        return Agent(
            identity: identity, session: session, client: client, homeCell: release.region)
    }

    /// Re-reports the home position, e.g. after the harness has moved the
    /// clock into a new epoch, and returns the (possibly new) cell.
    func refreshRegion() async throws -> RegionCellID {
        try await client.updatePosition(identity.home).region
    }

    // MARK: Organiser

    func host(_ activity: NewActivity) async throws -> ActivityDetail {
        try await client.createActivity(activity)
    }

    // MARK: Seeker

    func discover(reachMetres: Int) async throws -> [ActivitySummary] {
        try await client.discover(reachMetres: reachMetres).activities
    }

    func join(_ activity: ActivityID) async throws -> ActivityDetail {
        try await client.join(activity)
    }

    func leave(_ activity: ActivityID) async throws {
        try await client.leave(activity)
    }

    // MARK: Chat

    @discardableResult
    func say(_ text: String, in activity: ActivityID) async throws -> ChatMessage {
        try await client.post(NewChatMessage(body: text), to: activity)
    }

    func chat(in activity: ActivityID, after: ChatMessageID? = nil) async throws -> [ChatMessage] {
        try await client.messages(in: activity, after: after).messages
    }

    // MARK: Safety

    func block(_ other: UserID) async throws { try await client.block(other) }
    func unblock(_ other: UserID) async throws { try await client.unblock(other) }
}

/// Scaffold for the adversary agent (exposé Appendix H, A1–A4).
///
/// Step 36 fills in the concrete attacks — A1 trilateration, A2 boundary
/// probing, A3 averaging, A4 flood — and writes their pass criteria into
/// `docs/evaluation/preregistration.md` before the first run. Until then the
/// adversary only onboards like any agent, so the type and seam exist and the
/// scenario runner can already name it.
struct Adversary: Sendable {
    let agent: Agent

    static func onboard(_ identity: SyntheticUser, using base: APIClient) async throws -> Adversary
    {
        Adversary(agent: try await Agent.onboard(identity, using: base))
    }
}

/// Helpers that build valid request bodies for the scripted flows, so a
/// scenario does not repeat the boilerplate.
enum Sample {
    /// A plausible, filter-clean activity whose meeting point is in Bern. The
    /// organiser's region comes from their last reported position, not from
    /// this meeting point.
    static func activity(kind: ActivityKind = .trailRunning, startingIn: TimeInterval = 86_400)
        -> NewActivity
    {
        NewActivity(
            kind: kind,
            title: "Morning session",
            description: "A relaxed outing for the group. Meet at the pin.",
            requiredLevel: .beginner,
            startsAt: Date().addingTimeInterval(startingIn),
            meetingPoint: MeetingPoint(
                latitude: 46.948, longitude: 7.447, label: "Car park at the trailhead"))
    }
}
