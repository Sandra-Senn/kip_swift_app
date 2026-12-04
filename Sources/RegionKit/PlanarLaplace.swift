import Foundation

/// Planar Laplace noise for geo-indistinguishability (Andrés et al., 2013;
/// exposé Appendix G, step 2). A position is moved by a random displacement
/// before it is snapped to the grid: direction θ uniform on [0, 2π), distance
/// r = −(1/ε)·(W₋₁((p − 1)/e) + 1) with p uniform on [0, 1), the inverse of
/// the radial CDF C(r) = 1 − (1 + εr)·e^(−εr).
public struct PlanarLaplace: Sendable {
    /// ε·r₉₀ = −W₋₁(−0.1/e) − 1: the noise stays within r₉₀ with probability 0.9.
    static let r90Factor = 3.889720169867429

    /// Privacy parameter ε, per metre.
    public let epsilon: Double

    public init(epsilon: Double) throws(NoiseError) {
        guard epsilon.isFinite, epsilon > 0 else { throw .invalidParameter }
        self.epsilon = epsilon
    }

    /// ε chosen so that 90 % of the noise stays within `r90Metres`.
    public init(r90Metres: Double) throws(NoiseError) {
        guard r90Metres.isFinite, r90Metres > 0 else { throw .invalidParameter }
        try self.init(epsilon: Self.r90Factor / r90Metres)
    }

    /// The exposé's proposal r₉₀ ≈ c/2; the final value is set in ADR-0002.
    public init(cellEdge: CellEdge) {
        epsilon = Self.r90Factor / (Double(cellEdge.metres) / 2)
    }

    public var r90Metres: Double { Self.r90Factor / epsilon }

    /// Probability that the displacement is at most `r` metres.
    public func cdf(_ r: Double) -> Double {
        guard r > 0 else { return 0 }
        let x = epsilon * r
        return 1 - (1 + x) * exp(-x)
    }

    /// The displacement distance for a uniform `p` in [0, 1).
    func radius(probability p: Double) -> Double {
        precondition((0..<1).contains(p), "p must be in [0, 1)")
        // (p − 1)/e lies in [−1/e, 0), the domain of W₋₁.
        let w = LambertW.minusOne((p - 1) / M_E) ?? -1
        return -(w + 1) / epsilon
    }

    /// A random displacement in metres. `rng` is only injected by tests; the
    /// public `perturb(_:)` always uses the system's secure generator.
    func displacement(
        using rng: inout some RandomNumberGenerator
    ) -> (east: Double, north: Double) {
        let theta = Double.random(in: 0..<(2 * .pi), using: &rng)
        let r = radius(probability: Double.random(in: 0..<1, using: &rng))
        return (r * cos(theta), r * sin(theta))
    }

    /// `point` moved by fresh planar Laplace noise, in the same projection.
    /// The result is as sensitive as a raw position: memory only, snap it to
    /// the grid and discard it.
    public func perturb(_ point: PlanarPoint) -> PlanarPoint {
        var rng = SystemRandomNumberGenerator()
        return perturb(point, using: &rng)
    }

    func perturb(_ point: PlanarPoint, using rng: inout some RandomNumberGenerator) -> PlanarPoint {
        let shift = displacement(using: &rng)
        return PlanarPoint(
            easting: point.easting + shift.east, northing: point.northing + shift.north,
            projection: point.projection)
    }
}

public enum NoiseError: Error, Equatable {
    /// ε or r₉₀ is not a positive finite number.
    case invalidParameter
}

/// The lower branch W₋₁ of the Lambert W function.
enum LambertW {
    /// W₋₁(x) for x in [−1/e, 0): the solution w ≤ −1 of w·eʷ = x. Nil outside
    /// the domain. A value a few ulps below −1/e (rounding) counts as −1/e.
    ///
    /// Start from the series at the branch point (x < −0.25) or the asymptotic
    /// expansion near zero, then refine with Halley's method.
    static func minusOne(_ x: Double) -> Double? {
        guard x < 0, x.isFinite else { return nil }
        let branch = 1 + M_E * x  // 0 at the branch point x = −1/e
        guard branch >= -1e-15 else { return nil }
        if branch <= 0 { return -1 }

        var w: Double
        if x < -0.25 {
            let p = -(2 * branch).squareRoot()
            w = -1 + p - p * p / 3 + 11.0 / 72 * p * p * p
        } else {
            let l1 = log(-x)
            let l2 = log(-l1)
            w = l1 - l2 + l2 / l1
        }

        for _ in 0..<50 {
            let ew = exp(w)
            let f = w * ew - x
            if f == 0 { break }
            let denominator = ew * (w + 1) - (w + 2) * f / (2 * (w + 1))
            guard denominator != 0, denominator.isFinite else { break }
            let step = f / denominator
            // Stay on the lower branch.
            let next = min(-1, w - step)
            if abs(next - w) <= 1e-15 * abs(w) {
                w = next
                break
            }
            w = next
        }
        return w
    }
}
