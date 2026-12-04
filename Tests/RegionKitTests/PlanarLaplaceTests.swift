import Foundation
import XCTest

@testable import RegionKit

/// Step 20: planar Laplace noise (Andrés et al., 2013; exposé Appendix G, step 2).
final class PlanarLaplaceTests: XCTestCase {
    // MARK: Lambert W₋₁

    /// Reference values from an independent bisection on w·eʷ = x in Python.
    func testLambertWMinusOneReferenceValues() throws {
        for (x, expected) in [
            (-1 / M_E, -1.0), (-0.3, -1.7813370234216275), (-0.2, -2.542641357773526),
            (-0.1, -3.577152063957297), (-0.01, -6.472775124394005),
            (-1e-5, -14.163600815810184), (-1e-12, -31.06717284201723),
            (-1e-300, -697.3227762954602),
        ] {
            let w = try XCTUnwrap(LambertW.minusOne(x), "\(x)")
            XCTAssertEqual(w, expected, accuracy: 1e-13 * abs(expected), "\(x)")
        }
    }

    func testLambertWMinusOneSolvesTheEquationOnItsWholeDomain() throws {
        var rng = SplitMix64(seed: 20)
        for _ in 0..<10_000 {
            // Dense near both ends of the domain: the branch point and zero.
            let x = -exp(-Double.random(in: 1...700, using: &rng))
            let near = -1 / M_E + Double.random(in: 0...1e-3, using: &rng)
            for value in [x, near] {
                let w = try XCTUnwrap(LambertW.minusOne(value), "\(value)")
                XCTAssertLessThanOrEqual(w, -1)
                XCTAssertEqual(w * exp(w), value, accuracy: 1e-14 * abs(value) + 1e-17, "\(value)")
            }
        }
    }

    func testLambertWMinusOneDomain() {
        XCTAssertEqual(LambertW.minusOne((-1 / M_E).nextDown), -1)  // rounding just below −1/e
        for x in [0, 1e-9, -0.5, -.infinity, .nan] {
            XCTAssertNil(LambertW.minusOne(x), "\(x)")
        }
    }

    // MARK: ε and r₉₀

    func testEpsilonFromR90() throws {
        XCTAssertEqual(
            PlanarLaplace.r90Factor, -LambertW.minusOne(-0.1 / M_E)! - 1, accuracy: 1e-14)
        let noise = try PlanarLaplace(r90Metres: 2_500)
        XCTAssertEqual(noise.epsilon * 2_500, 3.889720169867429, accuracy: 1e-14)
        XCTAssertEqual(noise.r90Metres, 2_500, accuracy: 1e-9)
        XCTAssertEqual(noise.cdf(2_500), 0.9, accuracy: 1e-14)
    }

    /// Exposé proposal: r₉₀ ≈ c/2 (fixed later in ADR-0002).
    func testCellEdgeGivesHalfTheEdgeAsR90() throws {
        let noise = PlanarLaplace(cellEdge: try CellEdge(metres: 10_000))
        XCTAssertEqual(noise.r90Metres, 5_000, accuracy: 1e-9)
    }

    func testInvalidParametersAreRejected() {
        for value in [0, -1, .nan, .infinity] {
            XCTAssertThrowsError(try PlanarLaplace(epsilon: value)) { error in
                XCTAssertEqual(error as? NoiseError, .invalidParameter)
            }
            XCTAssertThrowsError(try PlanarLaplace(r90Metres: value)) { error in
                XCTAssertEqual(error as? NoiseError, .invalidParameter)
            }
        }
    }

    // MARK: Radius distribution

    func testRadiusIsTheInverseOfTheCDF() throws {
        let noise = try PlanarLaplace(r90Metres: 2_500)
        XCTAssertEqual(noise.radius(probability: 0), 0)
        for p in stride(from: 0.001, to: 1, by: 0.001) {
            XCTAssertEqual(noise.cdf(noise.radius(probability: p)), p, accuracy: 1e-12, "\(p)")
        }
        XCTAssertTrue(noise.radius(probability: 1.0.nextDown).isFinite)
    }

    /// Kolmogorov–Smirnov test of sampled radii against C(r) = 1 − (1 + εr)·e^(−εr).
    func testSampledRadiiFollowTheAnalyticalCDF() throws {
        let noise = try PlanarLaplace(r90Metres: 2_500)
        for seed: UInt64 in [1, 2, 3] {
            var rng = SplitMix64(seed: seed)
            let radii = (0..<5_000).map { _ in noise.displacement(using: &rng) }.map {
                ($0.east * $0.east + $0.north * $0.north).squareRoot()
            }
            let d = ksStatistic(radii, cdf: noise.cdf)
            // Critical value at α = 0.001: 1.95 / √n.
            XCTAssertLessThan(d, 1.95 / Double(radii.count).squareRoot(), "seed \(seed): D = \(d)")
        }
    }

    func testDirectionsAreUniform() throws {
        let noise = try PlanarLaplace(r90Metres: 2_500)
        var rng = SplitMix64(seed: 4)
        let angles = (0..<5_000).map { _ in noise.displacement(using: &rng) }.map {
            (atan2($0.north, $0.east) + 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
        }
        let d = ksStatistic(angles) { $0 / (2 * .pi) }
        XCTAssertLessThan(d, 1.95 / Double(angles.count).squareRoot(), "D = \(d)")
    }

    /// About 90 % of the noise stays within r₉₀, and it has no bias in any direction.
    func testShareWithinR90AndNoBias() throws {
        let noise = try PlanarLaplace(r90Metres: 2_500)
        var rng = SplitMix64(seed: 5)
        let n = 20_000
        let samples = (0..<n).map { _ in noise.displacement(using: &rng) }
        let within = samples.filter {
            ($0.east * $0.east + $0.north * $0.north).squareRoot() <= 2_500
        }
        XCTAssertEqual(Double(within.count) / Double(n), 0.9, accuracy: 0.01)
        // Each axis has standard deviation √3 / ε ≈ 1114 m; 4 σ / √n ≈ 31 m.
        let meanEast = samples.map(\.east).reduce(0, +) / Double(n)
        let meanNorth = samples.map(\.north).reduce(0, +) / Double(n)
        XCTAssertLessThan(
            abs(meanEast), 4 * 3.0.squareRoot() / noise.epsilon / Double(n).squareRoot())
        XCTAssertLessThan(
            abs(meanNorth), 4 * 3.0.squareRoot() / noise.epsilon / Double(n).squareRoot())
    }

    // MARK: Perturbing a position

    func testPerturbMovesThePointByTheDisplacementInTheSameProjection() throws {
        let noise = try PlanarLaplace(r90Metres: 2_500)
        let point = PlanarPoint(easting: 2_683_000, northing: 1_248_000, projection: .lv95)
        var a = SplitMix64(seed: 6), b = SplitMix64(seed: 6)
        let moved = noise.perturb(point, using: &a)
        let shift = noise.displacement(using: &b)
        XCTAssertEqual(moved.projection, .lv95)
        XCTAssertEqual(moved.easting, point.easting + shift.east)
        XCTAssertEqual(moved.northing, point.northing + shift.north)
    }

    /// The public entry point draws from the system's secure generator.
    func testPublicPerturbUsesFreshRandomness() throws {
        let noise = try PlanarLaplace(r90Metres: 2_500)
        let point = PlanarPoint(
            easting: 500_000, northing: 5_000_000, projection: .utm(zone: 32, hemisphere: .north))
        let results = Set((0..<100).map { _ in noise.perturb(point).easting })
        XCTAssertGreaterThan(results.count, 95)
        XCTAssertTrue(results.allSatisfy(\.isFinite))
    }

    // MARK: Helpers

    /// Largest distance between the empirical CDF of `values` and `cdf`.
    private func ksStatistic(_ values: [Double], cdf: (Double) -> Double) -> Double {
        let sorted = values.sorted()
        let n = Double(sorted.count)
        var d = 0.0
        for (i, value) in sorted.enumerated() {
            let f = cdf(value)
            d = max(d, Double(i + 1) / n - f, f - Double(i) / n)
        }
        return d
    }
}
