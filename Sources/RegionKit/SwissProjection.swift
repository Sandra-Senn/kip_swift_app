import Foundation

/// WGS84 ↔ LV95 with swisstopo's approximate formulas ("Approximate formulas
/// for the transformation between Swiss projection coordinates and WGS84").
/// Accuracy is about 1 m, which is far below the 5 km minimum cell edge.
enum SwissProjection {
    static func forward(latitude: Double, longitude: Double) -> (easting: Double, northing: Double)
    {
        // Auxiliary values: arc seconds relative to Bern, in units of 10 000".
        let p = (latitude * 3600 - 169_028.66) / 10_000
        let l = (longitude * 3600 - 26_782.5) / 10_000

        let easting =
            2_600_072.37
            + 211_455.93 * l
            - 10_938.51 * l * p
            - 0.36 * l * p * p
            - 44.54 * l * l * l
        let northing =
            1_200_147.07
            + 308_807.95 * p
            + 3_745.25 * l * l
            + 76.63 * p * p
            - 194.56 * l * l * p
            + 119.79 * p * p * p
        return (easting, northing)
    }

    static func inverse(easting: Double, northing: Double) -> (latitude: Double, longitude: Double)
    {
        // Auxiliary values: metres relative to Bern, in units of 1 000 km.
        let y = (easting - 2_600_000) / 1_000_000
        let x = (northing - 1_200_000) / 1_000_000

        let l =
            2.677_909_4
            + 4.728_982 * y
            + 0.791_484 * y * x
            + 0.130_6 * y * x * x
            - 0.043_6 * y * y * y
        let p =
            16.902_389_2
            + 3.238_272 * x
            - 0.270_978 * y * y
            - 0.002_528 * x * x
            - 0.044_7 * y * y * x
            - 0.014_0 * x * x * x
        // Units of 10 000" → degrees.
        return (p * 100 / 36, l * 100 / 36)
    }
}
