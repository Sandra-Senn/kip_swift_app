import Foundation

/// Length limits for user-entered text, counted in characters as the user sees them.
public enum Limits {
    public static let displayName = 1...40
    public static let activityTitle = 3...80
    public static let activityDescription = 0...2000
    public static let meetingPointLabel = 1...80
    public static let chatMessage = 1...2000
    public static let maxCountries = 250
}

/// One problem with one field of a request.
public struct FieldError: Hashable, Sendable, Codable {
    public enum Reason: Hashable, Sendable, Codable {
        case tooShort(min: Int)
        case tooLong(max: Int)
        case invalidCharacters
        case duplicate
        case tooMany(max: Int)
        case outOfRange
        case notInFuture
    }

    public let field: String
    public let reason: Reason

    public init(_ field: String, _ reason: Reason) {
        self.field = field
        self.reason = reason
    }
}

/// Thrown by `validated()` with every problem found, not only the first,
/// so the client can mark all invalid fields at once.
public struct ValidationFailure: Error, Hashable, Sendable {
    public let errors: [FieldError]
}

/// Collects field errors while a request is checked.
struct Validator {
    private(set) var errors: [FieldError] = []

    mutating func add(_ field: String, _ reason: FieldError.Reason) {
        errors.append(FieldError(field, reason))
    }

    /// Trims surrounding whitespace, checks characters and length, and
    /// returns the trimmed text.
    ///
    /// Single-line text may not contain any control character. Multi-line
    /// text may contain line breaks; "\r\n" and "\r" become "\n".
    mutating func text(
        _ value: String, field: String, length: ClosedRange<Int>, multiline: Bool = false
    ) -> String {
        var text = value
        if multiline {
            text = text.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        let hasForbiddenControl = text.unicodeScalars.contains { scalar in
            scalar.properties.generalCategory == .control && !(multiline && scalar == "\n")
        }
        if hasForbiddenControl {
            add(field, .invalidCharacters)
        }
        if text.count < length.lowerBound {
            add(field, .tooShort(min: length.lowerBound))
        } else if text.count > length.upperBound {
            add(field, .tooLong(max: length.upperBound))
        }
        return text
    }

    func finish() throws(ValidationFailure) {
        if !errors.isEmpty {
            throw ValidationFailure(errors: errors)
        }
    }
}
