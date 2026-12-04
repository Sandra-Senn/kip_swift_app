import Foundation

/// A day in the Gregorian calendar, without time or time zone.
/// In JSON it is a "YYYY-MM-DD" string.
public struct CalendarDate: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Nil if the day does not exist (e.g. 2001-02-29) or the year is
    /// outside 1...9999.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1,
            day <= Self.daysIn(month: month, year: year)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses exactly "YYYY-MM-DD".
    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The day `date` falls on in UTC.
    public init(utcDayOf date: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = parts.year!
        self.month = parts.month!
        self.day = parts.day!
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let date = CalendarDate(string) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Expected a date as YYYY-MM-DD")
        }
        self = date
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: CalendarDate, rhs: CalendarDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// Completed years from this date to `today`. Someone born on 29
    /// February has their birthday on 1 March in other years.
    public func age(on today: CalendarDate) -> Int {
        let years = today.year - year
        return (today.month, today.day) < (month, day) ? years - 1 : years
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
}

/// Why a sign-in was refused. Sent as the error `reason`, so the app can
/// react, e.g. ask for the birth date on `birthDateRequired`.
public enum AuthFailure: String, Codable, Sendable, CaseIterable {
    /// The identity token is invalid, expired, for another app, or its
    /// nonce does not match. HTTP 401.
    case invalidIdentityToken
    /// A new account needs a birth date for the 18+ gate. HTTP 403.
    case birthDateRequired
    /// The birth date is in the future or implausibly far back. HTTP 422.
    case invalidBirthDate
    /// Under 18: no account is created. HTTP 403.
    case underage
}

/// The 18+ gate at sign-up (exposé MVP item 4). The birth date is only
/// checked, never stored.
public enum AgeGate {
    public static let minimumAge = 18
    public static let maximumAge = 130

    /// Nil if `birthDate` lets a new account be created on `today`.
    /// Ages are counted in UTC days.
    public static func refusal(birthDate: CalendarDate?, today: CalendarDate) -> AuthFailure? {
        guard let birthDate else { return .birthDateRequired }
        guard birthDate <= today else { return .invalidBirthDate }
        let age = birthDate.age(on: today)
        if age > maximumAge { return .invalidBirthDate }
        if age < minimumAge { return .underage }
        return nil
    }
}

/// Request body for Sign in with Apple.
///
/// Holds no user-written text, so it is not `ContainsUserText`.
public struct SignInRequest: Hashable, Codable, Sendable {
    /// The identity token (JWT) from `ASAuthorizationAppleIDCredential`.
    public var identityToken: String
    /// The raw nonce. Its SHA-256 (lowercase hex) was set as the nonce of
    /// the Apple request, so a token captured elsewhere cannot be replayed
    /// without it.
    public var nonce: String
    /// Needed only when the sign-in creates the account (18+ gate).
    public var birthDate: CalendarDate?

    public init(identityToken: String, nonce: String, birthDate: CalendarDate? = nil) {
        self.identityToken = identityToken
        self.nonce = nonce
        self.birthDate = birthDate
    }
}

/// A server session, returned after a successful sign-in. Send `token` as
/// `Authorization: Bearer <token>` with every request.
public struct AuthSession: Hashable, Codable, Sendable, AllowListedResponse {
    public var token: String
    public var expiresAt: Date
    public var user: User

    public init(token: String, expiresAt: Date, user: User) {
        self.token = token
        self.expiresAt = expiresAt
        self.user = user
    }

    public static let allowedFieldPaths: Set<String> =
        Set(["token", "expiresAt"]).union(
            FieldAllowList.nest(User.allowedFieldPaths, under: "user"))
}
