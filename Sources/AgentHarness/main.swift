import AsyncHTTPClient
import Foundation
import UnhingedCore

// Agent-based app test (exposé Appendix H). This is the executable entry
// point for Phase 5. Step 33 lands the API client, the synthetic population
// and agents A, B and the adversary seam. The reference oracle (34), the
// scenario table P1–P4/N1–N5 (35), the concrete adversary attacks (36) and
// the CI job (37) build on what is here.
//
// Usage:
//   AgentHarness                         # offline: print a population preview
//   AgentHarness --url http://host:8080  # online: run the A/B smoke flow
//   [--seed <uint>] [--count <int>]
//
// The base URL may also come from HARNESS_BASE_URL. Without a URL the harness
// touches no network, so it is safe to run anywhere; the CI job passes a URL.

struct Config {
    var baseURL: String?
    var seed: UInt64 = 1
    var count: Int = 8

    static func parse(_ arguments: [String], environment: [String: String]) -> Config {
        var config = Config()
        config.baseURL = environment["HARNESS_BASE_URL"]
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            let value = index + 1 < arguments.count ? arguments[index + 1] : nil
            switch argument {
            case "--url": config.baseURL = value; index += 2
            case "--seed": config.seed = value.flatMap(UInt64.init) ?? config.seed; index += 2
            case "--count": config.count = value.flatMap(Int.init) ?? config.count; index += 2
            default: index += 1
            }
        }
        return config
    }
}

func printPopulationPreview(_ config: Config) {
    let population = Population.make(count: config.count, seed: config.seed)
    print("Synthetic population: \(population.count) users, seed \(config.seed).")
    print("See docs/datasheet.md for how it is built.\n")
    for user in population.prefix(5) {
        let kinds = user.profile.skills.map(\.kind.rawValue).joined(separator: ", ")
        print(
            "  \(user.subject)  born \(user.birthDate)  "
                + "home \(user.home.latitude),\(user.home.longitude)  [\(kinds)]")
    }
    if population.count > 5 { print("  … and \(population.count - 5) more") }
    print("\nNo --url given, so nothing was sent to a server.")
}

/// The A/B smoke flow: A hosts an activity, B (co-located for the smoke)
/// discovers and joins it, and they exchange a chat message. It is a sanity
/// check that the whole path is wired, not a pass/fail scenario — those come
/// with the reference oracle and scenario table (steps 34–35).
func runSmoke(_ config: Config, baseURL: String, http: HTTPClient) async throws {
    let base = APIClient(baseURL: baseURL, http: http)
    let population = Population.make(count: max(config.count, 2), seed: config.seed)

    print("Resetting the server and fixing the clock and seed…")
    try await base.reset()
    try await base.setSeed(config.seed)
    try await base.setClock(Date(timeIntervalSince1970: 1_767_225_600))  // 2026-01-01Z

    let hostAgent = try await Agent.onboard(population[0], using: base)
    let seeker = try await Agent.onboard(population[1], using: base)
    // Co-locate the seeker with the host for the smoke, so discovery is
    // guaranteed regardless of where the two random positions landed.
    _ = try await seeker.client.updatePosition(hostAgent.identity.home)
    print("Onboarded host \(hostAgent.identity.subject) and seeker \(seeker.identity.subject).")

    let hosted = try await hostAgent.host(Sample.activity())
    print("Host created activity \(hosted.activity.id) in cell \(hosted.activity.region).")

    let found = try await seeker.discover(reachMetres: 100_000)
    guard found.contains(where: { $0.id == hosted.activity.id }) else {
        throw SmokeFailure("seeker did not discover the host's activity within 100 km")
    }
    _ = try await seeker.join(hosted.activity.id)
    print("Seeker discovered and joined the activity.")

    try await seeker.say("Hi! Looking forward to it.", in: hosted.activity.id)
    let seen = try await hostAgent.chat(in: hosted.activity.id)
    guard seen.contains(where: { $0.authorID == seeker.userID }) else {
        throw SmokeFailure("host did not see the seeker's chat message")
    }
    print("Chat round-trip worked. Smoke flow passed.")
}

struct SmokeFailure: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

// MARK: Entry point

let config = Config.parse(CommandLine.arguments, environment: ProcessInfo.processInfo.environment)

guard let baseURL = config.baseURL else {
    printPopulationPreview(config)
    exit(0)
}

let http = HTTPClient(eventLoopGroupProvider: .singleton)
var failed = false
do {
    try await runSmoke(config, baseURL: baseURL, http: http)
} catch {
    FileHandle.standardError.write(Data("harness: \(error)\n".utf8))
    failed = true
}
do {
    // Pin the result to Void to select the async `shutdown()` overload over
    // the one that returns an EventLoopFuture.
    let _: Void = try await http.shutdown()
} catch {
    FileHandle.standardError.write(Data("harness: shutdown failed: \(error)\n".utf8))
}
exit(failed ? 1 : 0)
