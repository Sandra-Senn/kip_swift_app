import Foundation

/// A restricted-term list for one jurisdiction and language, loaded from a
/// JSON file in `config/` (exposé appendix D: the rules are
/// jurisdiction-specific and kept in configuration, not in code).
///
/// ```json
/// {
///   "name": "illegal-activity",
///   "jurisdiction": "CH",
///   "language": "en",
///   "terms": [
///     { "term": "cocaine*", "basis": "BetmG SR 812.121" },
///     { "term": "sell* gun*", "basis": "WG SR 514.54" }
///   ]
/// }
/// ```
///
/// Term syntax:
/// - A term is one or more words. A word matches a whole word of the text,
///   never part of one, so `meth` does not match `method`.
/// - A word ending in `*` also matches longer words that start with it:
///   `gun*` matches `guns` and `gunshop`.
/// - Words of a multi-word term match in order, with at most one other word
///   between them (`sell my guns`), or written together as one word
///   (`sellguns`, `sell-guns`).
/// - Letters may be stretched in the text: `cocaine` matches `cocaaaine`.
/// - Terms are written in plain letters. The filter applies leetspeak,
///   look-alike letters and accents to the text, not to the terms.
public struct TermList: Sendable, Hashable {
    public let name: String
    public let jurisdiction: String
    public let language: String
    public let terms: [Term]

    public init(name: String, jurisdiction: String, language: String, terms: [Term]) {
        self.name = name
        self.jurisdiction = jurisdiction
        self.language = language
        self.terms = terms
    }

    /// Reads a list from JSON and checks every term.
    public init(json: Data) throws {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: json)
        } catch {
            throw TermListError.invalidJSON(String(describing: error))
        }
        guard !file.terms.isEmpty else { throw TermListError.noTerms }
        var seen = Set<[Term.Word]>()
        let terms = try file.terms.map { entry in
            let term = try Term(entry.term)
            guard seen.insert(term.words).inserted else {
                throw TermListError.duplicateTerm(entry.term)
            }
            return term
        }
        self.init(
            name: file.name, jurisdiction: file.jurisdiction, language: file.language,
            terms: terms)
    }

    public init(contentsOf url: URL) throws {
        try self.init(json: try Data(contentsOf: url))
    }

    private struct File: Decodable {
        struct Entry: Decodable {
            let term: String
            /// The legal basis, for whoever maintains the list. Not used.
            let basis: String?
        }

        let name: String
        let jurisdiction: String
        let language: String
        let terms: [Entry]
    }
}

public enum TermListError: Error, Hashable, Sendable {
    case invalidJSON(String)
    case noTerms
    case duplicateTerm(String)
    case invalidTerm(String)
}

/// One restricted term, parsed from the list syntax (see `TermList`).
public struct Term: Sendable, Hashable {
    struct Word: Sendable, Hashable {
        /// Normalised letters, grouped into runs of the same letter.
        let runs: [Run]
        let isPrefix: Bool
    }

    struct Run: Sendable, Hashable {
        let scalar: Unicode.Scalar
        let count: Int
    }

    /// The term as written in the list, e.g. `sell* gun*`.
    public let text: String
    let words: [Word]

    public init(_ text: String) throws(TermListError) {
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard !parts.isEmpty else { throw .invalidTerm(text) }
        var words: [Word] = []
        for part in parts {
            let isPrefix = part.hasSuffix("*")
            let body = isPrefix ? part.dropLast() : part[...]
            let letters = Normaliser.termWord(String(body))
            // A word must be plain letters or digits that survive
            // normalisation unchanged in length, so that a typo such as
            // "co,caine" or a stray "*" is caught here.
            guard !letters.isEmpty, letters.count == body.unicodeScalars.count,
                letters.allSatisfy({
                    $0.properties.isAlphabetic || $0.properties.numericType != nil
                })
            else {
                throw .invalidTerm(text)
            }
            words.append(Word(runs: Self.runs(letters), isPrefix: isPrefix))
        }
        self.text = parts.joined(separator: " ")
        self.words = words
    }

    /// The term written together as one word (`sell* gun*` → `sellgun*`):
    /// inner words match exactly, the last keeps its prefix mark.
    var joined: Word? {
        guard words.count > 1, let last = words.last else { return nil }
        var runs: [Run] = []
        for run in words.flatMap(\.runs) {
            if let previous = runs.last, previous.scalar == run.scalar {
                runs[runs.count - 1] = Run(scalar: run.scalar, count: previous.count + run.count)
            } else {
                runs.append(run)
            }
        }
        return Word(runs: runs, isPrefix: last.isPrefix)
    }

    private static func runs(_ letters: [Unicode.Scalar]) -> [Run] {
        var runs: [Run] = []
        for letter in letters {
            if let previous = runs.last, previous.scalar == letter {
                runs[runs.count - 1] = Run(scalar: letter, count: previous.count + 1)
            } else {
                runs.append(Run(scalar: letter, count: 1))
            }
        }
        return runs
    }
}
