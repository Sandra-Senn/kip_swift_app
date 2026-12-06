import AsyncHTTPClient
import Foundation
import UnhingedCore

// Agent-based app test (exposé Appendix H). This is the executable entry
// point for Phase 5. Step 33 landed the API client, the synthetic population
// and agents A, B and the adversary seam; steps 34–35 add the reference oracle
// and the table-driven scenario runner (P1–P4, N1–N5, V1). The concrete
// adversary attacks (36) and the CI job (37) build on what is here.
//
// Usage:
//   AgentHarness                         # offline: print a population preview
//   AgentHarness --url http://host:8080  # online: run the scenario suite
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

/// Runs the full scenario table (P1–P4, N1–N5, V1) against the backend and
/// prints one line per scenario. P1 subsumes the old A/B smoke flow (A hosts, B
/// discovers, joins and chats). Throws if any scenario failed, so the process
/// exits non-zero and CI goes red (exposé Appendix H: a red scenario blocks
/// merging). A scenario the oracle could not decide is reported as SKIP, not a
/// failure.
func runScenarios(_ config: Config, baseURL: String, http: HTTPClient) async throws {
    let runner = ScenarioRunner(base: APIClient(baseURL: baseURL, http: http), seed: config.seed)
    print("Running \(Scenarios.all.count) scenarios against \(baseURL), seed \(config.seed)…\n")
    let results = await runner.runAll()

    var failed = 0
    for result in results {
        let mark: String
        switch result.outcome {
        case .pass: mark = "PASS"
        case .fail: mark = "FAIL"; failed += 1
        case .skip: mark = "SKIP"
        }
        print("[\(mark)] \(result.id.rawValue.uppercased())  \(result.detail)")
    }
    let passed = results.filter { $0.outcome == .pass }.count
    let skipped = results.filter { $0.outcome == .skip }.count
    print("\n\(passed) passed, \(failed) failed, \(skipped) skipped of \(results.count).")
    if failed > 0 { throw HarnessFailure("\(failed) scenario(s) failed") }
}

/// Runs the four adversary attacks (A1–A4) against the backend, one fresh set-up
/// each, and prints a line per attack. Pass criteria are pre-registered in
/// `docs/evaluation/preregistration.md`; a failed attack is a privacy failure and
/// exits non-zero so CI blocks (step 37).
func runAdversary(_ config: Config, baseURL: String, http: HTTPClient) async throws {
    let suite = AdversarySuite(base: APIClient(baseURL: baseURL, http: http), seed: config.seed)
    print("\nAdversary attacks A1–A4 (criteria: docs/evaluation/preregistration.md)…")
    let reports = await suite.runAll()

    var failed = 0
    for report in reports {
        let mark = report.passed ? "PASS" : "FAIL"
        if !report.passed { failed += 1 }
        print("[\(mark)] \(report.attack)  \(report.detail)")
    }
    print("\nAdversary: \(reports.count - failed) passed, \(failed) failed of \(reports.count).")
    if failed > 0 { throw HarnessFailure("\(failed) adversary attack(s) failed") }
}

struct HarnessFailure: Error, CustomStringConvertible {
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
    try await runScenarios(config, baseURL: baseURL, http: http)
    try await runAdversary(config, baseURL: baseURL, http: http)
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
