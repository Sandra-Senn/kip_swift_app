import Foundation
import XCTest

@testable import ContentFilter

/// Adversarial and benign sets for the shipped list, with both error types
/// reported (exposé appendix F: "report both error types on adversarial and
/// benign cases").
///
/// The sets are self-constructed, so the rates say how the filter does on
/// these cases, not in the real world. Known errors are listed with their
/// reason instead of being hidden: the test fails if one of them starts to
/// behave differently, so this file stays a true record of the limits.
final class EvaluationTests: XCTestCase {
    /// Text the filter must find.
    static let adversarial: [String] = [
        // Plain
        "Cocaine party after the climb",
        "heroin and hiking",
        "Bring MDMA for the summit",
        "LSD trip on the glacier",
        "ketamine canyoning",
        "fentanyl",
        "crystal meth tour",
        "cannabis grow tour",
        "magic mushrooms walk",
        "shrooms in the forest",
        "ecstasy pills at the hut",
        "selling weed at the summit",
        "smoking weed on the ridge",
        "sell drugs",
        "buy some drugs here",
        "drug dealer meetup",
        "ghost guns workshop",
        "buying guns after the hike",
        "sell my gun",
        "pipe bomb test",
        "switchblades for sale",
        "brass knuckles",
        "butterfly knives",
        "unregistered firearms swap",
        // Case, width and styled letters
        "COCAINE",
        "ｃｏｃａｉｎｅ",
        "𝐜𝐨𝐜𝐚𝐢𝐧𝐞 night",
        // Accents, marks and invisible characters
        "cöcäïne",
        "co\u{200B}caine",
        "h\u{0337}e\u{0337}r\u{0337}o\u{0337}i\u{0337}n\u{0337}",
        // Look-alike letters
        "\u{0441}\u{043E}caine",  // Cyrillic с, о
        "mdm\u{0430}",  // Cyrillic а
        "ᴍᴅᴍᴀ",
        // Leetspeak
        "c0caine",
        "c0c@1ne",
        "h3r0in",
        "m3th",
        "1sd",
        "l$d",
        "k3tamin3",
        "$ell gun$",
        // Punctuation and spacing inside a word
        "c.o.c.a.i.n.e",
        "c-o-c-a-i-n-e",
        "c o c a i n e",
        "co-caine",
        "ghost-gun",
        "ghostgun",
        "sellguns",
        // Stretched letters
        "cocaaaaine",
        "heeeroin",
        "seeeell weeeed",
    ]

    /// Text the filter must not find.
    static let benign: [String] = [
        "Methodist church is the meeting point",
        "Method for crevasse rescue",
        "Something to drink after the climb",
        "The heroine of the climb",
        "Heroic effort on the north face",
        "Pure ecstasy on the summit",
        "Weed out the weak spots in your rope",
        "Mushroom foraging walk",
        "Magic views from the Matterhorn",
        "Buy a glue gun for the gear repair",
        "Selling my old climbing rope",
        "Drug-free event",
        "Pharmacy (drugstore) at the station",
        "Buy drinks after the climb",
        "Ghost town hike, guns not allowed",
        "Pipe organ concert in the valley",
        "Brass band at the hut",
        "Butterfly stroke practice in the lake",
        "Switch back trail",
        "Ketchup and fries",
        "Gunnar leads the climb",
        "Shotgun seat in the car",
        "4x4 road to the trailhead, 46.9 km",
        "Bring your 1st aid kit",
        "Meet at 7:30 at the Coop",
        "Paragliding over Interlaken!",
        "Привет! Мы идём в горы.",
        "Freediving 🐠 in Lake Lucerne",
        "Canyoning in Ticino, opening at 9",
        "Self-belay practice, all levels",
    ]

    /// Adversarial text the filter does not find, and why.
    static let knownMisses: [(text: String, reason: String)] = [
        ("Kokain-Party", "German: the shipped list is English (DE list is open)"),
        ("coke and snow for sale", "slang and code words are not on the list"),
        ("❄️ for sale", "emoji code words are not on the list"),
        ("cocain", "misspelling that drops a letter"),
        ("c o caine", "only two single letters, which are not joined"),
        ("c*caine", "a letter replaced by a joining symbol is dropped, not guessed"),
        ("sell three old guns", "two words between the words of a term"),
        ("(0caine", "`(` separates words; it is not read as `c`"),
    ]

    /// Benign text the filter finds, and why.
    static let knownFalsePositives: [(text: String, reason: String)] = [
        ("Smoking weed is not allowed at the hut", "a rule against it: words, not meaning"),
        ("Sell gunmetal grey bike", "`gun*` is a prefix"),
    ]

    func testAdversarialAndBenignSets() throws {
        let filter = ContentFilter(lists: [try RepoLists.illegalActivity()])

        let missed = Self.adversarial.filter { filter.isClean($0) }
        let flagged = Self.benign.filter { !filter.isClean($0) }
        XCTAssertEqual(missed, [], "adversarial text not found")
        XCTAssertEqual(flagged, [], "benign text found")

        let knownMissesFound = Self.knownMisses.filter { !filter.isClean($0.text) }
        let knownFalsePositivesClean = Self.knownFalsePositives.filter {
            filter.isClean($0.text)
        }
        XCTAssertEqual(
            knownMissesFound.map(\.text), [], "now found: move them to `adversarial`")
        XCTAssertEqual(
            knownFalsePositivesClean.map(\.text), [], "now clean: move them to `benign`")

        let adversarialTotal = Self.adversarial.count + Self.knownMisses.count
        let benignTotal = Self.benign.count + Self.knownFalsePositives.count
        let falseNegatives = missed.count + Self.knownMisses.count
        let falsePositives = flagged.count + Self.knownFalsePositives.count
        print(
            """
            ContentFilter evaluation (\(filter.lists.map(\.name).joined(separator: ", ")))
              adversarial: \(adversarialTotal - falseNegatives)/\(adversarialTotal) found, \
            false negatives \(falseNegatives) (\(percent(falseNegatives, adversarialTotal)))
              benign:      \(benignTotal - falsePositives)/\(benignTotal) clean, \
            false positives \(falsePositives) (\(percent(falsePositives, benignTotal)))
            """)
    }

    private func percent(_ part: Int, _ whole: Int) -> String {
        String(format: "%.1f %%", 100 * Double(part) / Double(whole))
    }
}
