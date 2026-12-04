import Foundation
import XCTest

@testable import UnhingedCore

final class ChatFlagTests: XCTestCase {
    private func message(flag: MessageFlag?, decision: FlagDecision?) -> ChatMessage {
        var message = Samples.message
        message.flag = flag
        message.yourDecision = decision
        return message
    }

    func testOnlyAnUndecidedFlaggedMessageNeedsReview() {
        XCTAssertFalse(message(flag: nil, decision: nil).needsReview)
        XCTAssertTrue(message(flag: .possibleHarassment, decision: nil).needsReview)
        XCTAssertFalse(message(flag: .possibleHarassment, decision: .keep).needsReview)
        XCTAssertFalse(message(flag: .possibleHarassment, decision: .report).needsReview)
    }

    func testUnflaggedMessageHasNoFlagFieldsInJSON() throws {
        let data = try Samples.encode(message(flag: nil, decision: nil))
        let paths = try FieldAllowList.fieldPaths(inJSON: data)
        XCTAssertFalse(paths.contains("flag"))
        XCTAssertFalse(paths.contains("yourDecision"))
    }

    func testRawValuesAreStable() throws {
        XCTAssertEqual(MessageFlag.possibleHarassment.rawValue, "possible_harassment")
        XCTAssertEqual(FlagDecision.keep.rawValue, "keep")
        XCTAssertEqual(FlagDecision.report.rawValue, "report")
        let review = try Samples.encode(FlaggedMessageReview(decision: .report))
        XCTAssertEqual(String(decoding: review, as: UTF8.self), #"{"decision":"report"}"#)
    }

    func testUnknownDecisionIsRejected() {
        let data = Data(#"{"decision":"delete"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(FlaggedMessageReview.self, from: data))
    }
}
