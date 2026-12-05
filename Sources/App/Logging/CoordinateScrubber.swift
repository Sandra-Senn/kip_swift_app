import Foundation
import Logging
import UnhingedCore

/// Finds and removes coordinates in free text: log messages, metadata,
/// error descriptions, and in the L1 test, database rows (exposé
/// Appendix G, test L1: "no raw coordinates in logs or database").
///
/// It errs towards redacting: a timing such as `0.1234 s` is redacted
/// too, which costs a log reader little. What it does not catch on
/// purpose: a lone number with fewer than three decimals (about 1 km or
/// coarser, below the cell edge of at least 5 km), comma decimals
/// (`46,948`), which cannot be told apart from lists, and geohashes, which
/// cannot be told apart from other words. Code must still not log
/// positions; this is the safety net, not the rule.
public enum CoordinateScrubber {
    /// What a redacted coordinate is replaced with.
    public static let placeholder = "[coordinate]"

    /// Patterns in the order they are applied. Wider patterns (pairs, WKT)
    /// come first, so the narrower ones do not leave half a pair behind.
    static let patterns: [NSRegularExpression] = [
        // WKT, e.g. SRID=4326;POINT(7.4474 46.948) or POINT Z (…).
        #"(?:SRID=\d+;)?\b(?:MULTI)?(?:POINT|LINESTRING|POLYGON)\s*Z?\s*\([^)]*\)+"#,
        // EWKB/WKB of a point as hex, as PostGIS prints a geometry.
        #"\b01010000(?:00|20)[0-9a-f]{32,}\b"#,
        // Degrees, minutes, seconds: 46°56'52.8"N.
        #"\b\d{1,3}\s*°\s*\d{1,2}\s*['′](?:\s*\d{1,2}(?:\.\d+)?\s*["″])?\s*[NSEW]?"#,
        // Decimal degrees with a degree sign: 46.95°.
        #"-?\b\d{1,3}\.\d+\s*°\s*[NSEW]?"#,
        // A named value: lat=46.9, "longitude": 7, easting: 2600000.
        #"\b(?:lat|lng|lon|long|latitude|longitude|easting|northing)\b["']?\s*[:=]\s*["']?\s*-?\d+(?:\.\d+)?"#,
        // A pair of decimal numbers with two or more decimals: 46.95, 7.44.
        #"(?<![\w.])(?<!\d:)-?\d{1,3}\.\d{2,}\s*[,;/ ]\s*-?\d{1,3}\.\d{2,}(?![\d.])"#,
        // Projected metres (LV95, UTM): 2600000.5, or a pair of 6–7 digit numbers.
        #"(?<![\w.])\d{6,7}\.\d+(?![\d.])"#,
        #"(?<![\w.:-])\d{6,7}\s*[,;/ ]\s*\d{6,7}(?![\w.:])"#,
        // A single number with three or more decimals (about 100 m or finer).
        // Not after "12:" so fractional seconds of a time are left alone.
        #"(?<![\w.])(?<!\d:)-?\d{1,3}\.\d{3,}(?![\d.])"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// `text` with every coordinate replaced by `placeholder`.
    public static func scrub(_ text: String) -> String {
        guard text.contains(where: \.isNumber) else { return text }
        var result = text
        for pattern in patterns {
            let range = NSRange(result.startIndex..., in: result)
            result = pattern.stringByReplacingMatches(
                in: result, range: range,
                withTemplate: NSRegularExpression.escapedTemplate(
                    for: placeholder))
        }
        return result
    }

    /// True if `scrub` would change `text`.
    public static func containsCoordinate(_ text: String) -> Bool {
        scrub(text) != text
    }

    /// Metadata with every value scrubbed. A key that names a position
    /// (`FieldAllowList.looksLikeCoordinate`, e.g. `latitude`, `location`)
    /// loses its value entirely, whatever the value looks like.
    public static func scrub(_ metadata: Logger.Metadata) -> Logger.Metadata {
        metadata.reduce(into: [:]) { result, entry in
            result[entry.key] =
                FieldAllowList.looksLikeCoordinate(entry.key)
                ? .string(placeholder) : scrub(entry.value)
        }
    }

    static func scrub(_ value: Logger.Metadata.Value) -> Logger.Metadata.Value {
        switch value {
        case .string(let text): .string(scrub(text))
        case .stringConvertible(let convertible): .string(scrub(convertible.description))
        case .array(let values): .array(values.map(scrub))
        case .dictionary(let metadata): .dictionary(scrub(metadata))
        }
    }
}
