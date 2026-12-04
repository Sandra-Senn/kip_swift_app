import Foundation

/// Transverse Mercator with Krüger's series to order n⁶ (Karney 2011,
/// "Transverse Mercator with an accuracy of a few nanometers"). Accurate to
/// well under 1 mm within a few thousand km of the central meridian.
struct TransverseMercator: Sendable {
    let k0: Double
    let e: Double
    /// A: radius of the rectifying sphere; A·π/2 is the quarter meridian.
    let rectifyingRadius: Double
    let alpha: [Double]
    let beta: [Double]

    static let wgs84 = TransverseMercator(
        semiMajorAxis: 6_378_137, flattening: 1 / 298.257_223_563, k0: 0.9996)

    init(semiMajorAxis a: Double, flattening f: Double, k0: Double) {
        self.k0 = k0
        e = (f * (2 - f)).squareRoot()
        let n = f / (2 - f)
        let n2 = n * n, n3 = n2 * n, n4 = n3 * n, n5 = n4 * n, n6 = n5 * n
        rectifyingRadius = a / (1 + n) * (1 + n2 / 4 + n4 / 64 + n6 / 256)
        alpha = [
            n / 2 - 2 * n2 / 3 + 5 * n3 / 16 + 41 * n4 / 180 - 127 * n5 / 288 + 7891 * n6 / 37800,
            13 * n2 / 48 - 3 * n3 / 5 + 557 * n4 / 1440 + 281 * n5 / 630 - 1_983_433 * n6
                / 1_935_360,
            61 * n3 / 240 - 103 * n4 / 140 + 15061 * n5 / 26880 + 167_603 * n6 / 181_440,
            49561 * n4 / 161_280 - 179 * n5 / 168 + 6_601_661 * n6 / 7_257_600,
            34729 * n5 / 80640 - 3_418_889 * n6 / 1_995_840,
            212_378_941 * n6 / 319_334_400,
        ]
        beta = [
            n / 2 - 2 * n2 / 3 + 37 * n3 / 96 - n4 / 360 - 81 * n5 / 512 + 96199 * n6 / 604_800,
            n2 / 48 + n3 / 15 - 437 * n4 / 1440 + 46 * n5 / 105 - 1_118_711 * n6 / 3_870_720,
            17 * n3 / 480 - 37 * n4 / 840 - 209 * n5 / 4480 + 5569 * n6 / 90720,
            4397 * n4 / 161_280 - 11 * n5 / 504 - 830_251 * n6 / 7_257_600,
            4583 * n5 / 161_280 - 108_847 * n6 / 3_991_680,
            20_648_693 * n6 / 638_668_800,
        ]
    }

    /// Degrees in, metres out (relative to the central meridian and equator).
    func forward(latitude: Double, longitude: Double, centralMeridian: Double) -> (
        x: Double, y: Double
    ) {
        let phi = latitude * .pi / 180
        let lambda = Projector.wrapLongitude(longitude - centralMeridian) * .pi / 180

        // Conformal latitude via τ = tan φ.
        let tau = tan(phi)
        let sigma = sinh(e * atanh(e * tau / (1 + tau * tau).squareRoot()))
        let tauPrime = tau * (1 + sigma * sigma).squareRoot() - sigma * (1 + tau * tau).squareRoot()

        let xiPrime = atan2(tauPrime, cos(lambda))
        let etaPrime = asinh(
            sin(lambda) / (tauPrime * tauPrime + cos(lambda) * cos(lambda)).squareRoot())

        var xi = xiPrime, eta = etaPrime
        for (index, a) in alpha.enumerated() {
            let j = Double(2 * (index + 1))
            xi += a * sin(j * xiPrime) * cosh(j * etaPrime)
            eta += a * cos(j * xiPrime) * sinh(j * etaPrime)
        }
        return (k0 * rectifyingRadius * eta, k0 * rectifyingRadius * xi)
    }

    /// Metres in (relative to the central meridian and equator), degrees out.
    func inverse(x: Double, y: Double, centralMeridian: Double) -> (
        latitude: Double, longitude: Double
    ) {
        let xi = y / (k0 * rectifyingRadius)
        let eta = x / (k0 * rectifyingRadius)

        var xiPrime = xi, etaPrime = eta
        for (index, b) in beta.enumerated() {
            let j = Double(2 * (index + 1))
            xiPrime -= b * sin(j * xi) * cosh(j * eta)
            etaPrime -= b * cos(j * xi) * sinh(j * eta)
        }

        let tauPrime =
            sin(xiPrime)
            / (sinh(etaPrime) * sinh(etaPrime) + cos(xiPrime) * cos(xiPrime)).squareRoot()

        // Newton iteration for τ from τ' (Karney 2011, eq. 19–21).
        let e2 = e * e
        var tau = tauPrime
        for _ in 0..<10 {
            let sigma = sinh(e * atanh(e * tau / (1 + tau * tau).squareRoot()))
            let tauI = tau * (1 + sigma * sigma).squareRoot() - sigma * (1 + tau * tau).squareRoot()
            let delta =
                (tauPrime - tauI) / (1 + tauI * tauI).squareRoot()
                * (1 + (1 - e2) * tau * tau) / ((1 - e2) * (1 + tau * tau).squareRoot())
            tau += delta
            if abs(delta) < 1e-12 { break }
        }

        let latitude = atan(tau) * 180 / .pi
        let longitude = atan2(sinh(etaPrime), cos(xiPrime)) * 180 / .pi + centralMeridian
        return (latitude, longitude)
    }
}
