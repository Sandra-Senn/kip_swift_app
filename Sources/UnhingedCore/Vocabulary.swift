/// Activities the app supports.
///
/// Anything not on the list is `other` together with a short free-text
/// name (`otherName`), which the server scans with the restricted-term
/// filter like every other user text (see `ContainsUserText`).
///
/// The raw values are part of the API and must not change.
public enum ActivityKind: String, Codable, Hashable, Sendable, CaseIterable {
    case alpineTouring = "alpine_touring"
    case canyoning
    case caving
    case climbing
    case freediving
    case iceClimbing = "ice_climbing"
    case mountaineering
    case paragliding
    case trailRunning = "trail_running"
    case whitewater
    case other
}

/// Self-assessed experience, ordered from least to most.
public enum ExperienceLevel: String, Codable, Hashable, Sendable, CaseIterable, Comparable {
    case beginner
    case intermediate
    case advanced
    case expert

    public static func < (lhs: Self, rhs: Self) -> Bool {
        let order = allCases
        return order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
    }
}

/// An ISO 3166-1 alpha-2 country code such as "CH".
///
/// Only the format is checked (two ASCII letters, stored upper-case), not
/// whether the code is currently assigned.
public struct CountryCode: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: String

    /// Returns nil unless `string` is exactly two ASCII letters.
    public init?(_ string: String) {
        let scalars = Array(string.unicodeScalars)
        guard scalars.count == 2,
            scalars.allSatisfy({ ("A"..."Z").contains($0) || ("a"..."z").contains($0) })
        else { return nil }
        rawValue = string.uppercased()
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let code = CountryCode(string) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Not an ISO 3166-1 alpha-2 code")
        }
        self = code
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var description: String { rawValue }
}

/// Opaque ID of a released region cell (exposé Appendix G).
///
/// RegionKit (Phase 3) defines what goes inside. Clients only compare and
/// display it; it never contains a coordinate the client could read.
public struct RegionCellID: Hashable, Codable, Sendable, CustomStringConvertible {
    public static let maxLength = 64

    public let rawValue: String

    /// Returns nil for an empty string, non-ASCII text or more than `maxLength` characters.
    public init?(_ rawValue: String) {
        guard !rawValue.isEmpty, rawValue.utf8.count <= Self.maxLength,
            rawValue.unicodeScalars.allSatisfy({ $0.isASCII && !$0.properties.isWhitespace })
        else { return nil }
        self.rawValue = rawValue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let cell = RegionCellID(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Invalid region cell ID")
        }
        self = cell
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }
}
