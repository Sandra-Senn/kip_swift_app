import Foundation

/// Length limits for user-entered text, counted in characters as the user sees them.
public enum Limits {
    public static let displayName = 1...40
    public static let activityTitle = 3...80
    public static let activityDescription = 0...2000
    public static let meetingPointLabel = 1...80
    public static let chatMessage = 1...2000
    public static let otherActivityName = 2...40
    public static let maxCountries = 250
    /// How many `other` activities one profile may list.
    public static let maxOtherSkills = 5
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
        case required
        case notAllowed
        /// The content filter found a restricted term. Which term is not
        /// said, so the filter cannot be probed term by term.
        case restrictedContent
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

    /// For checks outside UnhingedCore, such as the server's content filter.
    public init(errors: [FieldError]) {
        self.errors = errors
    }
}

/// The body of a 422 for a request that fails validation. It lists every
/// field error, and has the same `error` and `reason` keys as every other
/// error body of the server.
public struct ValidationErrorResponse: Hashable, Codable, Sendable, AllowListedResponse {
    public var error: Bool
    public var reason: String
    public var errors: [FieldError]

    public init(_ failure: ValidationFailure) {
        self.error = true
        self.reason = "Invalid request"
        self.errors = failure.errors
    }

    /// `FieldError.Reason` encodes as an object with one key, the case name,
    /// holding the associated values (`{"tooLong": {"max": 40}}`).
    public static let allowedFieldPaths: Set<String> = [
        "error", "reason", "errors[].field",
        "errors[].reason.tooShort.min", "errors[].reason.tooLong.max",
        "errors[].reason.invalidCharacters", "errors[].reason.duplicate",
        "errors[].reason.tooMany.max", "errors[].reason.outOfRange",
        "errors[].reason.notInFuture", "errors[].reason.required",
        "errors[].reason.notAllowed", "errors[].reason.restrictedContent",
    ]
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

    /// Checks the free-text name that goes with an activity kind: required
    /// for `.other`, not allowed for any listed kind. Returns it trimmed.
    mutating func otherName(_ name: String?, kind: ActivityKind, field: String) -> String? {
        switch (kind, name) {
        case (.other, nil):
            add(field, .required)
            return nil
        case (.other, let name?):
            return text(name, field: field, length: Limits.otherActivityName)
        case (_, nil):
            return nil
        case (_, .some):
            add(field, .notAllowed)
            return nil
        }
    }

    func finish() throws(ValidationFailure) {
        if !errors.isEmpty {
            throw ValidationFailure(errors: errors)
        }
    }
}

/// One piece of text a user wrote that other users will see, and what the
/// server does when the content filter matches it.
public struct UserText: Hashable, Sendable {
    public enum OnMatch: Hashable, Sendable {
        /// Refuse the request (422). For public text: profiles and activities.
        case reject
        /// Deliver it, but flag it for the recipients, who decide whether to
        /// report it or keep it (chat messages, like Hinge).
        case flagForRecipients
    }

    public let field: String
    public let text: String
    public let onMatch: OnMatch

    public init(field: String, text: String, onMatch: OnMatch = .reject) {
        self.field = field
        self.text = text
        self.onMatch = onMatch
    }
}

/// A request with user-written text that the content filter (ContentFilter,
/// Phase 4) scans on the server before it is stored.
///
/// List every such field here: the server scans exactly this list, so a
/// field that is missing is never scanned.
public protocol ContainsUserText {
    var userTexts: [UserText] { get }
}
