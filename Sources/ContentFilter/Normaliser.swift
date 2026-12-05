import Foundation

/// One character of normalised text and the letters it may stand for.
///
/// A plain letter stands for itself. A leetspeak character stands for itself
/// and for the letters it imitates: `1` for `1`, `i` and `l`.
struct Glyph: Hashable, Sendable {
    let options: [Unicode.Scalar]

    func matches(_ scalar: Unicode.Scalar) -> Bool { options.contains(scalar) }
}

/// A word of normalised text.
typealias Token = [Glyph]

/// Turns user text into tokens that evasions cannot hide from.
///
/// The steps, in order:
/// 1. Lower case, then compatibility decomposition (NFKD). Fullwidth,
///    mathematical, circled and superscript letters become plain letters, and
///    accents come off as separate marks.
/// 2. Combining marks (accents, "Zalgo" text, variation selectors) and
///    invisible format characters (zero-width space and joiner, soft hyphen)
///    are dropped.
/// 3. Look-alike letters from other scripts (Cyrillic `о`, Greek `ο`, small
///    capitals) become the Latin letter they imitate.
/// 4. The text is split into words at whitespace and at separating
///    punctuation (`,` `;` `/` `(` …). Joining punctuation inside a word
///    (`.` `-` `_` `*` `'` …) is dropped, so `c.o.c.a.i.n.e` is one word.
/// 5. Leetspeak: in a word that has a letter, digits and symbols such as
///    `@` and `$` also stand for the letters they imitate.
/// 6. Three or more single-character words in a row are joined into one
///    word, so `c o c a i n e` is one word.
///
/// The result is only used for matching. The stored text is never changed.
enum Normaliser {
    static func tokens(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var chunk: [Unicode.Scalar] = []
        for scalar in cleanScalars(text) {
            if isSeparator(scalar) {
                appendChunk(chunk, to: &tokens)
                chunk.removeAll(keepingCapacity: true)
            } else {
                chunk.append(scalar)
            }
        }
        appendChunk(chunk, to: &tokens)
        return joinSpacedLetters(tokens)
    }

    /// The letters of one word of a term, normalised like user text but
    /// without leetspeak: term lists are written in plain letters.
    static func termWord(_ word: String) -> [Unicode.Scalar] {
        cleanScalars(word).filter { !isSeparator($0) && !isJoiner($0) }
    }

    // MARK: Steps 1–3

    static func cleanScalars(_ text: String) -> [Unicode.Scalar] {
        var result: [Unicode.Scalar] = []
        result.reserveCapacity(text.unicodeScalars.count)
        let decomposed = text.lowercased().decomposedStringWithCompatibilityMapping
        for scalar in decomposed.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark, .format:
                continue
            default:
                break
            }
            if let replacement = lookalikes[scalar] {
                result.append(contentsOf: replacement.unicodeScalars)
            } else {
                result.append(scalar)
            }
        }
        return result
    }

    /// Letters that look like a Latin letter, or are written as Latin letters
    /// in plain ASCII. A small, hand-picked subset of Unicode's confusables
    /// (UTS #39): the letters an evasion is likely to use. Lower case only,
    /// because the text is lower-cased first.
    static let lookalikes: [Unicode.Scalar: String] = [
        // Cyrillic
        "а": "a", "в": "b", "е": "e", "з": "3", "к": "k", "м": "m", "н": "h", "о": "o", "п": "n",
        "р": "p", "с": "c", "т": "t", "у": "y", "х": "x", "ѕ": "s", "і": "i", "ј": "j", "ԁ": "d",
        "ԛ": "q", "ԝ": "w", "ӏ": "l", "ь": "b",
        // Greek
        "α": "a", "β": "b", "γ": "y", "ε": "e", "η": "n", "ι": "i", "κ": "k", "ν": "v", "ο": "o",
        "ρ": "p", "τ": "t", "υ": "u", "χ": "x", "ω": "w",
        // Latin letters without a decomposition, and small capitals
        "ß": "ss", "æ": "ae", "œ": "oe", "ø": "o", "đ": "d", "ł": "l", "ħ": "h", "ı": "i",
        "ɩ": "i", "ɡ": "g", "ᴀ": "a", "ʙ": "b", "ᴄ": "c", "ᴅ": "d", "ᴇ": "e", "ɢ": "g",
        "ʜ": "h", "ɪ": "i", "ᴊ": "j", "ᴋ": "k", "ʟ": "l", "ᴍ": "m", "ɴ": "n", "ᴏ": "o",
        "ᴘ": "p", "ʀ": "r", "ꜱ": "s", "ᴛ": "t", "ᴜ": "u", "ᴠ": "v", "ᴡ": "w", "ʏ": "y",
        "ᴢ": "z",
    ]

    // MARK: Steps 4–5

    /// Punctuation inside a word that is dropped instead of splitting it.
    static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        joiners.contains(scalar)
    }

    static let joiners: Set<Unicode.Scalar> = [
        ".", "-", "_", "*", "'", "`", "~", "^", "\u{2019}", "\u{2018}", "\u{00B7}", "\u{2022}",
        "\u{2027}", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}",
    ]

    /// Characters that stand for letters in leetspeak. Each also stands for
    /// itself, so a term with a digit (`2c-b`) still matches.
    static let leet: [Unicode.Scalar: [Unicode.Scalar]] = [
        "0": ["o"], "1": ["i", "l"], "2": ["z"], "3": ["e"], "4": ["a"], "5": ["s"],
        "6": ["g", "b"], "7": ["t"], "8": ["b"], "9": ["g"], "@": ["a"], "$": ["s"],
        "!": ["i", "l"], "|": ["l", "i"], "+": ["t"], "€": ["e"], "£": ["l"], "¢": ["c"],
    ]

    static func isSeparator(_ scalar: Unicode.Scalar) -> Bool {
        if isJoiner(scalar) || leet[scalar] != nil { return false }
        let properties = scalar.properties
        return !(properties.isAlphabetic || properties.numericType != nil)
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic
    }

    private static func appendChunk(_ chunk: [Unicode.Scalar], to tokens: inout [Token]) {
        // Symbols at the end of a word are punctuation ("speed!", "x|"); at
        // the start they may be leetspeak ("$peed", "@cid").
        var end = chunk.endIndex
        while end > chunk.startIndex, !isLetter(chunk[end - 1]),
            !(chunk[end - 1].properties.numericType != nil)
        {
            end -= 1
        }
        let word = chunk[chunk.startIndex..<end].filter { !isJoiner($0) }
        guard !word.isEmpty else { return }

        let hasLetter = word.contains(where: isLetter)
        let token = word.map { scalar -> Glyph in
            if hasLetter, let letters = leet[scalar] {
                return Glyph(options: [scalar] + letters)
            }
            return Glyph(options: [scalar])
        }
        tokens.append(token)
    }

    // MARK: Step 6

    private static func joinSpacedLetters(_ tokens: [Token]) -> [Token] {
        var result: [Token] = []
        var run: [Token] = []
        func flush() {
            if run.count >= 3 {
                result.append(run.flatMap { $0 })
            } else {
                result.append(contentsOf: run)
            }
            run.removeAll()
        }
        for token in tokens {
            if token.count == 1 {
                run.append(token)
            } else {
                flush()
                result.append(token)
            }
        }
        flush()
        return result
    }
}
