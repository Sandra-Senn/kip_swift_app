import ContentFilter
import Foundation
import UnhingedCore
import Vapor

extension ContentFilter {
    /// The default list: illegal activities, Switzerland, English.
    static let defaultListPath = "config/restricted-terms/ch-en.json"

    /// Loads the list named by RESTRICTED_TERMS_FILE, or the default list,
    /// relative to the working directory. A missing or broken list stops the
    /// server from starting: running without the filter would let every
    /// restricted term through.
    static func fromEnvironment(workingDirectory: String) throws -> ContentFilter {
        var path = Environment.get("RESTRICTED_TERMS_FILE") ?? ""
        if path.isEmpty { path = defaultListPath }
        let url =
            path.hasPrefix("/")
            ? URL(fileURLWithPath: path)
            : URL(fileURLWithPath: workingDirectory).appendingPathComponent(path)
        do {
            return ContentFilter(lists: [try TermList(contentsOf: url)])
        } catch {
            throw DatabaseSettings.ConfigurationError.invalid("RESTRICTED_TERMS_FILE")
        }
    }

    /// Refuses `request` with 422 if a text that is public (`.reject`) has a
    /// restricted term, with one `restrictedContent` error per such field.
    /// The error names the field, never the term, so the filter cannot be
    /// probed term by term. Chat messages (`.flagForRecipients`) are never
    /// refused here; they are flagged by `chatFlag(for:)`.
    func refuseRestrictedTerms(in request: some ContainsUserText) throws {
        let errors = request.userTexts
            .filter { $0.onMatch == .reject && !isClean($0.text) }
            .map { FieldError($0.field, .restrictedContent) }
        if !errors.isEmpty {
            throw ValidationFailure(errors: errors)
        }
    }

    /// `.possibleHarassment` if any `.flagForRecipients` text of `request`
    /// has a restricted term, otherwise nil. The message is never refused:
    /// it is delivered and flagged for its recipients to judge (ADR-0003).
    /// The author is never told, so the filter cannot be probed by rewording.
    func chatFlag(for request: some ContainsUserText) -> MessageFlag? {
        let flagged = request.userTexts
            .contains { $0.onMatch == .flagForRecipients && !isClean($0.text) }
        return flagged ? .possibleHarassment : nil
    }
}

extension Application {
    private struct ContentFilterKey: StorageKey {
        typealias Value = ContentFilter
    }

    var contentFilter: ContentFilter {
        get {
            guard let filter = storage[ContentFilterKey.self] else {
                fatalError("The content filter is not configured; call configure(_:) first")
            }
            return filter
        }
        set { storage[ContentFilterKey.self] = newValue }
    }
}
