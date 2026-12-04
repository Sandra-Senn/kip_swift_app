import Foundation

/// A UUID tagged with the kind of thing it identifies.
///
/// `UserID` and `ActivityID` are different types, so passing an activity ID
/// where a user ID is expected does not compile. In JSON the ID is a plain
/// UUID string.
public struct TypedID<Tag>: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UUID.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue.uuidString }
}

/// Phantom tags for `TypedID`. They have no values.
public enum IDTag {
    public enum User {}
    public enum Activity {}
    public enum ChatMessage {}
}

public typealias UserID = TypedID<IDTag.User>
public typealias ActivityID = TypedID<IDTag.Activity>
public typealias ChatMessageID = TypedID<IDTag.ChatMessage>
