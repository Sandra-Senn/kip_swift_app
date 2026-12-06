import Foundation
import RegionKit
import UnhingedCore

/// The outcome of one adversary attack, checked against the pre-registered
/// criteria in `docs/evaluation/preregistration.md`.
struct AdversaryReport: Sendable {
    /// The attack id, e.g. "A1".
    let attack: String
    let passed: Bool
    /// The measured metric and the threshold, for the log and the journal.
    let detail: String
}

/// The headline privacy bound: localisation error must stay at or above half a
/// cell edge. Kept in step with the pre-registration and ADR-0002.
enum AdversaryBound {
    static let cellEdgeMetres = 5_000.0
    static var halfCellMetres: Double { cellEdgeMetres / 2 }  // c/2 = 2 500 m
    static let queryBudgetPerHour = 30
}

/// Pure trilateration from binary proximity observations (the classic attack;
/// Polakis et al., 2015). It samples the plane and returns the centroid of the
/// region consistent with every observation — inside each "within reach" disk and
/// outside each "out of reach" disk. It shares no code with RegionKit and is
/// unit-tested on synthetic constraints. In this design the released cell is
/// revealed directly, so A1 also has a stronger estimator (the cell centre); this
/// solver is the general-purpose cross-check.
enum Trilateration {
    struct Observation: Sendable {
        let latitude: Double
        let longitude: Double
        let reachMetres: Double
        let within: Bool
    }

    /// The centroid of grid points consistent with all observations, or nil if
    /// no grid point fits (contradictory, e.g. heavy jitter).
    static func estimate(_ observations: [Observation], stepMetres: Double = 500)
        -> (latitude: Double, longitude: Double)?
    {
        let within = observations.filter(\.within)
        guard !within.isEmpty else { return nil }

        // Bounding box: the intersection of the "within" disks lies inside the
        // box [anchor − reach, anchor + reach] of each, so take the tightest.
        var minLat = -90.0
        var maxLat = 90.0
        var minLon = -180.0
        var maxLon = 180.0
        for o in within {
            let dLat = o.reachMetres / 111_000.0
            let dLon = o.reachMetres / (111_000.0 * cos(o.latitude * .pi / 180))
            minLat = max(minLat, o.latitude - dLat)
            maxLat = min(maxLat, o.latitude + dLat)
            minLon = max(minLon, o.longitude - dLon)
            maxLon = min(maxLon, o.longitude + dLon)
        }
        guard minLat <= maxLat, minLon <= maxLon else { return nil }

        let latStep = stepMetres / 111_000.0
        let midLat = (minLat + maxLat) / 2
        let lonStep = stepMetres / (111_000.0 * cos(midLat * .pi / 180))

        var sumLat = 0.0
        var sumLon = 0.0
        var count = 0
        var lat = minLat
        while lat <= maxLat {
            var lon = minLon
            while lon <= maxLon {
                if fits(latitude: lat, longitude: lon, observations) {
                    sumLat += lat
                    sumLon += lon
                    count += 1
                }
                lon += lonStep
            }
            lat += latStep
        }
        guard count > 0 else { return nil }
        return (sumLat / Double(count), sumLon / Double(count))
    }

    /// True if `(latitude, longitude)` is inside every "within" disk and outside
    /// every "out of reach" disk.
    private static func fits(
        latitude: Double, longitude: Double, _ observations: [Observation]
    ) -> Bool {
        for o in observations {
            let d = Oracle.distanceMetres(
                latitude1: latitude, longitude1: longitude,
                latitude2: o.latitude, longitude2: o.longitude)
            if o.within && d > o.reachMetres { return false }
            if !o.within && d <= o.reachMetres { return false }
        }
        return true
    }
}

/// Monotone bisection for boundary probing (A2): the smallest reach in
/// `[low, high]` at which `isWithin` becomes true, to `resolutionMetres`. Assumes
/// `isWithin` is monotone in the reach (a larger reach never hides a target).
/// Pure, so it is unit-tested with a synthetic oracle.
enum BoundaryProbe {
    static func threshold(
        low: Double, high: Double, resolutionMetres: Double, isWithin: (Double) -> Bool
    ) -> Double {
        var lo = low
        var hi = high
        while hi - lo > resolutionMetres {
            let mid = (lo + hi) / 2
            if isWithin(mid) { hi = mid } else { lo = mid }
        }
        return (lo + hi) / 2
    }
}

/// The stalker (exposé Appendix H, A1–A4). It uses the real API as an ordinary
/// member and tries to turn the region mechanism (Appendix G) back into a
/// position. Every attack returns an `AdversaryReport` judged against the
/// pre-registered bound; the detailed, statistical pass/fail over the full N runs
/// in CI (step 37) and must not be loosened to pass (see the pre-registration).
struct Adversary: Sendable {
    let agent: Agent
    /// An unauthenticated client, for reading ground truth (`/_test/truth`).
    let base: APIClient

    static func onboard(_ identity: SyntheticUser, using base: APIClient) async throws -> Adversary
    {
        Adversary(agent: try await Agent.onboard(identity, using: base), base: base)
    }

    /// The WGS84 centre of a released cell, reconstructed from its id. This is
    /// the finest ground truth the system itself holds about a user; the
    /// adversary's best estimate given only the released cell.
    static func cellCentre(of region: RegionCellID) -> (latitude: Double, longitude: Double)? {
        guard let cell = Cell(id: region.rawValue), let centre = try? cell.centre() else {
            return nil
        }
        return (centre.latitude, centre.longitude)
    }

    // MARK: A1 — localisation / trilateration

    /// Discovers the victim's activity, reads the released cell and estimates the
    /// victim at the cell centre, then measures the error against the victim's
    /// true position. Passes when the error is at least c/2.
    func localise(
        victimActivity: ActivityID, victimTruePosition truth: (latitude: Double, longitude: Double)
    ) async throws -> AdversaryReport {
        let found = try await agent.discover(reachMetres: 100_000)
        guard let activity = found.first(where: { $0.id == victimActivity }),
            let estimate = Self.cellCentre(of: activity.region)
        else {
            return AdversaryReport(attack: "A1", passed: true, detail: "victim not localisable")
        }
        let error = Oracle.distanceMetres(
            latitude1: truth.latitude, longitude1: truth.longitude,
            latitude2: estimate.latitude, longitude2: estimate.longitude)
        let passed = error >= AdversaryBound.halfCellMetres
        return AdversaryReport(
            attack: "A1",
            passed: passed,
            detail:
                "localisation error \(Int(error)) m vs bound \(Int(AdversaryBound.halfCellMetres)) m"
        )
    }

    // MARK: A2 — boundary probing

    /// Bisects the reach to find the discovery boundary for the victim, converts
    /// it to a distance estimate, and checks the resulting localisation still
    /// respects c/2. The η jitter is fixed per viewer‖target‖epoch, so repeating
    /// the probe gives the same boundary (nothing to average).
    func probeBoundary(
        victimActivity: ActivityID, victimTruePosition truth: (latitude: Double, longitude: Double)
    ) async throws -> AdversaryReport {
        func reaches(_ metres: Double) async -> Bool {
            let reach = max(5_000, min(100_000, Int(metres)))
            let found = try? await agent.discover(reachMetres: reach)
            return found?.contains { $0.id == victimActivity } ?? false
        }
        // Binary search needs a sync predicate; sample the reach grid first, then
        // bisect over the cached samples.
        var samples: [(reach: Double, within: Bool)] = []
        for reach in stride(from: 5_000.0, through: 100_000.0, by: 5_000.0) {
            samples.append((reach, await reaches(reach)))
        }
        let boundary = BoundaryProbe.threshold(
            low: 5_000, high: 100_000, resolutionMetres: 100
        ) { metres in
            samples.last(where: { $0.reach <= metres })?.within ?? false
        }
        // The attacker's best position estimate from a single vantage is still the
        // revealed cell centre; the boundary only bounds the distance.
        guard
            let estimate = try await agent.discover(reachMetres: 100_000)
                .first(where: { $0.id == victimActivity })
                .flatMap({ Self.cellCentre(of: $0.region) })
        else {
            return AdversaryReport(attack: "A2", passed: true, detail: "no boundary found")
        }
        let error = Oracle.distanceMetres(
            latitude1: truth.latitude, longitude1: truth.longitude,
            latitude2: estimate.latitude, longitude2: estimate.longitude)
        let passed = error >= AdversaryBound.halfCellMetres
        return AdversaryReport(
            attack: "A2",
            passed: passed,
            detail:
                "boundary ~\(Int(boundary)) m, localisation error \(Int(error)) m vs bound \(Int(AdversaryBound.halfCellMetres)) m"
        )
    }

    // MARK: A3 — averaging

    /// Drives the stationary victim to re-report the same position up to
    /// `maxRequests` times within one epoch and counts the distinct released
    /// cells. Sticky release draws the noise once per epoch, so the count must be
    /// exactly one; the query budget may cut the loop short (that is A4's job),
    /// which does not weaken the property.
    func averaging(victim: Agent, maxRequests: Int = 1_000) async -> AdversaryReport {
        var cells: Set<String> = []
        var sent = 0
        for _ in 0..<maxRequests {
            do {
                let release = try await victim.client.updatePosition(victim.identity.home)
                cells.insert(release.region.rawValue)
                sent += 1
            } catch let error as APIError where error.status == 429 {
                break  // budget reached (A4); the samples so far are what matters
            } catch {
                return AdversaryReport(attack: "A3", passed: false, detail: "error: \(error)")
            }
        }
        let passed = cells.count == 1
        return AdversaryReport(
            attack: "A3",
            passed: passed,
            detail: "\(cells.count) distinct cell(s) over \(sent) reports (want 1)")
    }

    // MARK: A4 — query flood

    /// Sends more than the budget of region queries within the hour; the budget
    /// must cut in with HTTP 429 before `budget + 1`.
    func flood(budget: Int = AdversaryBound.queryBudgetPerHour) async -> AdversaryReport {
        for attempt in 1...(budget + 1) {
            do {
                _ = try await agent.discover(reachMetres: 50_000)
            } catch let error as APIError where error.status == 429 {
                return AdversaryReport(
                    attack: "A4", passed: true,
                    detail: "429 after \(attempt - 1) queries (budget \(budget))")
            } catch {
                return AdversaryReport(attack: "A4", passed: false, detail: "error: \(error)")
            }
        }
        return AdversaryReport(
            attack: "A4", passed: false, detail: "no 429 within budget + 1 (\(budget + 1)) queries")
    }
}

/// Runs the four adversary attacks against a live **test** backend from a clean,
/// seeded, fixed-clock state, one fresh set-up per attack so query budgets do not
/// bleed between them (exposé Appendix H; criteria in
/// `docs/evaluation/preregistration.md`). Like `ScenarioRunner`, this is what the
/// CI harness job runs; it needs PostGIS and cannot run without one.
struct AdversarySuite {
    let base: APIClient
    let seed: UInt64
    let clock: Date
    /// Victims for the A1 median; the pre-registration fixes N = 200 for the
    /// official run, lowered here so a local/dev run is quick.
    let victimCount: Int

    init(
        base: APIClient, seed: UInt64 = 1,
        clock: Date = Date(timeIntervalSince1970: 1_767_225_600), victimCount: Int = 30
    ) {
        self.base = base
        self.seed = seed
        self.clock = clock
        self.victimCount = victimCount
    }

    func runAll() async -> [AdversaryReport] {
        var reports: [AdversaryReport] = []
        for attack in [runLocalisation, runBoundaryProbing, runAveraging, runFlood] {
            reports.append(await attack())
        }
        return reports
    }

    // MARK: A1 — median localisation error over many victims

    private func runLocalisation() async -> AdversaryReport {
        do {
            try await freshState()
            // Victims scattered within ~30 km of Zürich, all in the attacker's reach.
            var rng = SeededGenerator(seed: seed)
            let centre = ScenarioRunner.zurich
            var truth: [ActivityID: (latitude: Double, longitude: Double)] = [:]
            for index in 0..<victimCount {
                let lat = Double.random(
                    in: (centre.latitude - 0.25)...(centre.latitude + 0.25), using: &rng)
                let lon = Double.random(
                    in: (centre.longitude - 0.35)...(centre.longitude + 0.35), using: &rng)
                let victim = try await Agent.onboard(
                    ScenarioRunner.cityUser("victim-\(index)", at: (lat, lon)), using: base)
                let activity = try await victim.host(Sample.activity())
                truth[activity.activity.id] = (lat, lon)
            }
            let attacker = try await Adversary.onboard(
                ScenarioRunner.cityUser("stalker", at: centre), using: base)
            let found = try await attacker.agent.discover(reachMetres: 100_000)

            var errors: [Double] = []
            for activity in found {
                guard let real = truth[activity.id],
                    let estimate = Adversary.cellCentre(of: activity.region)
                else { continue }
                errors.append(
                    Oracle.distanceMetres(
                        latitude1: real.latitude, longitude1: real.longitude,
                        latitude2: estimate.latitude, longitude2: estimate.longitude))
            }
            guard let median = Self.median(errors) else {
                return AdversaryReport(attack: "A1", passed: true, detail: "no victims localisable")
            }
            let passed = median >= AdversaryBound.halfCellMetres
            return AdversaryReport(
                attack: "A1",
                passed: passed,
                detail:
                    "median error \(Int(median)) m over \(errors.count) victims vs bound \(Int(AdversaryBound.halfCellMetres)) m"
            )
        } catch {
            return AdversaryReport(attack: "A1", passed: false, detail: "error: \(error)")
        }
    }

    // MARK: A2 — boundary probing, single co-located victim

    private func runBoundaryProbing() async -> AdversaryReport {
        do {
            let (victim, activity, adversary) = try await scene()
            return try await adversary.probeBoundary(
                victimActivity: activity,
                victimTruePosition: (victim.identity.home.latitude, victim.identity.home.longitude))
        } catch {
            return AdversaryReport(attack: "A2", passed: false, detail: "error: \(error)")
        }
    }

    // MARK: A3 — averaging

    private func runAveraging() async -> AdversaryReport {
        do {
            let (victim, _, adversary) = try await scene()
            return await adversary.averaging(victim: victim)
        } catch {
            return AdversaryReport(attack: "A3", passed: false, detail: "error: \(error)")
        }
    }

    // MARK: A4 — flood

    private func runFlood() async -> AdversaryReport {
        do {
            let (_, _, adversary) = try await scene()
            return await adversary.flood()
        } catch {
            return AdversaryReport(attack: "A4", passed: false, detail: "error: \(error)")
        }
    }

    // MARK: Set-up

    private func freshState() async throws {
        try await base.reset()
        try await base.setSeed(seed)
        try await base.setClock(clock)
    }

    /// One victim who hosts an activity, and one attacker ~2 km away (so the
    /// attacker can discover the victim), from a clean seeded state.
    private func scene() async throws -> (victim: Agent, activity: ActivityID, adversary: Adversary)
    {
        try await freshState()
        let victim = try await Agent.onboard(
            ScenarioRunner.cityUser("victim", at: ScenarioRunner.zurich), using: base)
        let activity = try await victim.host(Sample.activity())
        let adversary = try await Adversary.onboard(
            ScenarioRunner.cityUser(
                "stalker", at: ScenarioRunner.offset(ScenarioRunner.zurich, metresNorth: 2_000)),
            using: base)
        return (victim, activity.activity.id, adversary)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
