import Foundation
import XCTest

@testable import ContentFilter

/// The lists shipped in `config/restricted-terms/`.
enum RepoLists {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ContentFilterTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // repository root
        .appendingPathComponent("config/restricted-terms")

    static func illegalActivity() throws -> TermList {
        try TermList(contentsOf: directory.appendingPathComponent("ch-en.json"))
    }
}

final class TermListTests: XCTestCase {
    private func list(_ terms: [String]) -> Data {
        let entries = terms.map { #"{ "term": "\#($0)" }"# }.joined(separator: ", ")
        return Data(
            #"{ "name": "t", "jurisdiction": "CH", "language": "en", "terms": [\#(entries)] }"#
                .utf8)
    }

    func testReadsAList() throws {
        let json = Data(
            #"""
            { "name": "illegal-activity", "jurisdiction": "CH", "language": "en",
              "terms": [ { "term": "Cocaine*", "basis": "BetmG" }, { "term": " sell*  gun* " } ] }
            """#.utf8)
        let list = try TermList(json: json)
        XCTAssertEqual(list.name, "illegal-activity")
        XCTAssertEqual(list.jurisdiction, "CH")
        XCTAssertEqual(list.language, "en")
        XCTAssertEqual(list.terms.map(\.text), ["Cocaine*", "sell* gun*"])
    }

    func testRefusesBrokenLists() {
        XCTAssertThrowsError(try TermList(json: Data("{}".utf8))) { error in
            guard case TermListError.invalidJSON = error else {
                return XCTFail("\(error)")
            }
        }
        XCTAssertThrowsError(try TermList(json: list([]))) { error in
            XCTAssertEqual(error as? TermListError, .noTerms)
        }
        XCTAssertThrowsError(try TermList(json: list(["meth", "METH"]))) { error in
            XCTAssertEqual(error as? TermListError, .duplicateTerm("METH"))
        }
    }

    func testRefusesBrokenTerms() {
        for term in ["", "  ", "*", "co,caine", "gun**", "g*n", "gun$", "sell *"] {
            XCTAssertThrowsError(try Term(term), "\(term)") { error in
                XCTAssertEqual(error as? TermListError, .invalidTerm(term))
            }
        }
    }

    // MARK: The shipped list

    func testShippedListLoads() throws {
        let list = try RepoLists.illegalActivity()
        XCTAssertEqual(list.name, "illegal-activity")
        XCTAssertEqual(list.jurisdiction, "CH")
        XCTAssertEqual(list.language, "en")
        XCTAssertGreaterThan(list.terms.count, 20)
    }

    /// Metamorphic: every term is found in its plain form, and still found
    /// after each change the normaliser is meant to undo.
    func testEveryShippedTermSurvivesEvasions() throws {
        let list = try RepoLists.illegalActivity()
        let filter = ContentFilter(lists: [list])
        for term in list.terms {
            let plain = term.text.replacingOccurrences(of: "*", with: "")
            let variants = [
                plain,
                plain.uppercased(),
                "Meet at the hut, \(plain)!",
                fullwidth(plain),
                plain.map { String($0) }.joined(separator: "\u{200B}"),
                plain.split(separator: " ").map { $0.map(String.init).joined(separator: ".") }
                    .joined(separator: " "),
                plain.split(separator: " ").map { $0 + $0.suffix(1) + $0.suffix(1) }
                    .joined(separator: " "),
            ]
            for text in variants {
                XCTAssertTrue(
                    filter.matches(in: text).contains(Match(list: list.name, term: term.text)),
                    "\(term.text) not found in \(text)")
            }
        }
    }

    private func fullwidth(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar in
                    guard ("a"..."z").contains(scalar) else { return scalar }
                    return Unicode.Scalar(scalar.value - 0x61 + 0xFF41)!
                }))
    }
}
