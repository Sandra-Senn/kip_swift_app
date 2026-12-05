/// Restricted-term filter for user text (exposé section 4, safety layer;
/// ADR-0003).
///
/// The filter only reports matches. What happens on a match is decided by the
/// caller per field (`UserText.OnMatch` in UnhingedCore): public text is
/// refused, chat messages are flagged for their recipients.
///
/// How text is normalised is described in `Normaliser`, the term syntax in
/// `TermList`. A word filter misses what is not on its list and can be
/// evaded by text it does not normalise (exposé appendix F), so it is one
/// layer next to reporting and review, not the only one.
public struct ContentFilter: Sendable {
    public let lists: [TermList]

    /// Words a term's words may skip between them: `sell my guns` matches
    /// `sell* gun*`.
    static let maxGap = 1

    public init(lists: [TermList]) {
        self.lists = lists
    }

    /// Every term of every list found in `text`, in list order. Empty if the
    /// text is clean.
    public func matches(in text: String) -> [Match] {
        let tokens = Normaliser.tokens(text)
        var found: [Match] = []
        for list in lists {
            for term in list.terms where Self.contains(term, in: tokens) {
                found.append(Match(list: list.name, term: term.text))
            }
        }
        return found
    }

    public func isClean(_ text: String) -> Bool {
        matches(in: text).isEmpty
    }

    // MARK: Matching

    static func contains(_ term: Term, in tokens: [Token]) -> Bool {
        let joined = term.joined
        for start in tokens.indices {
            if matchesWords(term.words, from: start, in: tokens) { return true }
            if let joined, matches(joined, tokens[start]) { return true }
        }
        return false
    }

    /// True if `words` match tokens in order starting at `start`, with at
    /// most `maxGap` other tokens between two words.
    private static func matchesWords(_ words: [Term.Word], from start: Int, in tokens: [Token])
        -> Bool
    {
        guard let first = words.first else { return true }
        guard matches(first, tokens[start]) else { return false }
        let rest = Array(words.dropFirst())
        guard !rest.isEmpty else { return true }
        let next = start + 1
        let last = min(tokens.count - 1, next + maxGap)
        guard next <= last else { return false }
        return (next...last).contains { matchesWords(rest, from: $0, in: tokens) }
    }

    /// True if the whole token spells `word`, each run of a letter at least
    /// as long as in the word (stretched letters), or, for a prefix word,
    /// if the token starts with it.
    static func matches(_ word: Term.Word, _ token: Token) -> Bool {
        // Positions in the token where the runs matched so far can end. A set
        // rather than one position, because a leetspeak glyph may stand for
        // two different letters (`1` for `i` and `l`).
        var ends: Set<Int> = [0]
        for run in word.runs {
            var next = Set<Int>()
            for start in ends {
                var position = start
                while position < token.count, token[position].matches(run.scalar) {
                    position += 1
                    if position - start >= run.count { next.insert(position) }
                }
            }
            if next.isEmpty { return false }
            ends = next
        }
        return word.isPrefix || ends.contains(token.count)
    }
}

/// A term found in a text.
///
/// It names the list and the term, never where in the text it was found, so
/// a match can be counted or logged without copying user text.
public struct Match: Sendable, Hashable {
    public let list: String
    public let term: String
}
