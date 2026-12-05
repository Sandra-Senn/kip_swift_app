import XCTest

@testable import ContentFilter

/// Normalisation and the matching rules, each on its own (see `Normaliser`
/// and `TermList`).
final class MatchingTests: XCTestCase {
    private func makeFilter(_ terms: [String]) throws -> ContentFilter {
        ContentFilter(lists: [
            TermList(
                name: "test", jurisdiction: "CH", language: "en",
                terms: try terms.map { try Term($0) })
        ])
    }

    private func assertMatches(
        _ terms: [String], _ texts: [String], file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let filter = try makeFilter(terms)
        for text in texts {
            XCTAssertFalse(filter.isClean(text), "\(text) should match", file: file, line: line)
        }
    }

    private func assertClean(
        _ terms: [String], _ texts: [String], file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let filter = try makeFilter(terms)
        for text in texts {
            XCTAssertTrue(filter.isClean(text), "\(text) should not match", file: file, line: line)
        }
    }

    // MARK: Normalisation

    func testCaseWidthAndStyledLetters() throws {
        try assertMatches(
            ["cocaine"],
            ["COCAINE", "CoCaInE", "ｃｏｃａｉｎｅ", "𝐜𝐨𝐜𝐚𝐢𝐧𝐞", "𝓬𝓸𝓬𝓪𝓲𝓷𝓮", "ⓒⓞⓒⓐⓘⓝⓔ"])
    }

    func testAccentsMarksAndInvisibleCharactersAreDropped() throws {
        try assertMatches(
            ["cocaine"],
            [
                "cöcäïne", "c\u{0336}o\u{0336}caine", "co\u{200B}caine", "co\u{00AD}caine",
                "coc\u{200D}aine", "c\u{FE0F}ocaine",
            ])
    }

    func testLookalikeLettersFromOtherScripts() throws {
        // Cyrillic с, о, а, е and Greek ο, ι
        try assertMatches(
            ["cocaine"],
            ["\u{0441}\u{043E}\u{0441}\u{0430}ine", "c\u{03BF}ca\u{03B9}ne", "ᴄᴏᴄᴀɪɴᴇ"])
    }

    func testLeetspeak() throws {
        try assertMatches(["cocaine"], ["c0caine", "c0c@1ne", "coc4in3"])
        // `1` and `|` stand for both `i` and `l`.
        try assertMatches(["lsd"], ["1sd", "|sd", "l$d"])
        try assertMatches(["ill"], ["1ll", "i|l"])
    }

    func testDigitsWithoutLettersStayDigits() throws {
        // "11" alone is a number, not "ll" or "il".
        try assertClean(["ll", "il"], ["11", "route 11"])
        try assertMatches(["2cb"], ["2cb", "2-c-b"])
    }

    func testTrailingSymbolsArePunctuation() throws {
        try assertMatches(
            ["cocaine"], ["cocaine!", "cocaine!!!", "(cocaine)", "\"cocaine\"", "cocaine|"])
        try assertMatches(["speed"], ["$peed"])
    }

    func testJoiningPunctuationInsideAWord() throws {
        try assertMatches(
            ["cocaine"],
            ["c.o.c.a.i.n.e", "c-o-c-a-i-n-e", "co_caine", "co’caine", "c·o·c·a·i·n·e"])
    }

    func testSeparatingPunctuationSplitsWords() throws {
        try assertClean(["cocaine"], ["coc,aine", "coca/ine"])
    }

    func testSpacedLettersAreJoined() throws {
        try assertMatches(["cocaine"], ["c o c a i n e", "buy c o c a i n e now"])
        // Two single letters are not enough to join: "a b" is ordinary text.
        try assertClean(["ab"], ["a b"])
    }

    func testStretchedLetters() throws {
        try assertMatches(["cocaine"], ["cocaaaaine", "ccooccaaiinnee"])
        try assertMatches(["weed"], ["weeeeed"])
        // A double letter in the term needs at least two in the text.
        try assertClean(["weed"], ["wed"])
    }

    // MARK: Words and prefixes

    func testWholeWordsOnly() throws {
        try assertClean(["meth"], ["method", "something", "Methodist"])
        try assertClean(["heroin"], ["heroine", "heroic"])
        try assertMatches(["meth"], ["meth", "crystal meth."])
    }

    func testPrefixWords() throws {
        try assertMatches(["gun*"], ["gun", "guns", "gunshop"])
        try assertClean(["gun*"], ["shotgun", "begun"])
    }

    func testMultiWordTerms() throws {
        let term = ["sell* gun*"]
        try assertMatches(
            term, ["sell guns", "selling my gun", "SELL GUNS!", "sellguns", "sell-guns"])
        // At most one word between the words of a term, and in order.
        try assertClean(term, ["sell my old guns", "guns to sell", "sell", "gun"])
    }

    func testJoinedFormKeepsInnerWordsExact() throws {
        // "sellinggun" would need a gap inside one word; only the last word
        // of a joined term is a prefix.
        try assertClean(["sell* gun*"], ["sellinggun"])
        try assertMatches(["ghost gun*"], ["ghostgun", "ghostguns", "ghost-guns"])
    }

    // MARK: Results

    func testMatchesNameListAndTermOnly() throws {
        let filter = try makeFilter(["cocaine*", "sell* gun*"])
        XCTAssertEqual(
            filter.matches(in: "Sell guns and c0caine"),
            [
                Match(list: "test", term: "cocaine*"), Match(list: "test", term: "sell* gun*"),
            ])
        XCTAssertEqual(filter.matches(in: "Ski tour on the Haute Route"), [])
        XCTAssertTrue(filter.isClean(""))
    }

    func testListsAreCheckedInOrder() throws {
        let filter = ContentFilter(lists: [
            TermList(name: "first", jurisdiction: "CH", language: "en", terms: [try Term("a1")]),
            TermList(name: "second", jurisdiction: "CH", language: "en", terms: [try Term("a1")]),
        ])
        XCTAssertEqual(filter.matches(in: "a1").map(\.list), ["first", "second"])
    }

    func testLongTextStaysFast() throws {
        let filter = ContentFilter(lists: [try RepoLists.illegalActivity()])
        let text = String(repeating: "Let's meet at 7:30 for the ascent. ", count: 60)
        measure {
            XCTAssertTrue(filter.isClean(text))
        }
    }
}
