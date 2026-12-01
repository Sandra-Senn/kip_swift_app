import Foundation
import XCTest

@testable import UnhingedCore

/// V1: responses contain only allow-listed fields, and only member-only
/// types may contain coordinates.
final class FieldAllowListTests: XCTestCase {
    /// Encodes a fully populated sample and checks that its fields match the
    /// allow-list exactly. Adding a property without updating the allow-list
    /// (or the other way round) fails here.
    private func assertAllowListMatches<T: AllowListedResponse>(
        _ sample: T, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let paths = try FieldAllowList.fieldPaths(inJSON: Samples.encode(sample))
        XCTAssertEqual(paths, T.allowedFieldPaths, "\(T.self)", file: file, line: line)
        XCTAssertEqual(
            try FieldAllowList.violations(in: Samples.encode(sample), for: T.self), [],
            "\(T.self)", file: file, line: line)
    }

    func testAllowListsMatchEncodedFields() throws {
        try assertAllowListMatches(Samples.profile)
        try assertAllowListMatches(Samples.profile.publicView)
        try assertAllowListMatches(Samples.user)
        try assertAllowListMatches(Samples.summary)
        try assertAllowListMatches(Samples.detail)
        try assertAllowListMatches(Samples.message)
    }

    func testOnlyActivityDetailMayContainCoordinates() {
        XCTAssertTrue(ActivityDetail.mayContainCoordinates)
        XCTAssertFalse(ActivitySummary.mayContainCoordinates)
        XCTAssertFalse(PublicProfile.mayContainCoordinates)
        XCTAssertFalse(Profile.mayContainCoordinates)
        XCTAssertFalse(User.mayContainCoordinates)
        XCTAssertFalse(ChatMessage.mayContainCoordinates)
    }

    func testDiscoveryTypesHaveNoCoordinateLikeFields() {
        let types: [any AllowListedResponse.Type] = [
            ActivitySummary.self, PublicProfile.self, Profile.self, User.self, ChatMessage.self,
        ]
        for type in types {
            let leaks = type.allowedFieldPaths.filter(FieldAllowList.looksLikeCoordinate)
            XCTAssertEqual(leaks, [], "\(type)")
        }
    }

    func testPublicProfileHasNoRegion() {
        XCTAssertFalse(PublicProfile.allowedFieldPaths.contains("homeRegion"))
        XCTAssertFalse(ActivitySummary.allowedFieldPaths.contains { $0.hasPrefix("organiser") })
        XCTAssertFalse(ActivitySummary.allowedFieldPaths.contains { $0.hasPrefix("meetingPoint") })
    }

    func testUserWithoutProfileOmitsTheField() throws {
        let user = User(id: UserID(), profile: nil)
        let paths = try FieldAllowList.fieldPaths(inJSON: Samples.encode(user))
        XCTAssertEqual(paths, ["id"])
    }

    func testExtraFieldIsReported() throws {
        let json = Data(#"{"userID":"x","displayName":"A","email":"a@b.c"}"#.utf8)
        XCTAssertEqual(try FieldAllowList.violations(in: json, for: PublicProfile.self), ["email"])
    }

    func testCoordinateFieldIsReportedEvenIfNested() throws {
        let json = Data(#"{"id":"x","region":"c","extra":{"userLatitude":1,"lng":2}}"#.utf8)
        XCTAssertEqual(
            try FieldAllowList.violations(in: json, for: ActivitySummary.self),
            ["extra.lng", "extra.userLatitude"])
    }

    func testDistanceFieldIsReported() throws {
        let json = Data(#"[{"id":"x","distanceKm":3.2}]"#.utf8)
        XCTAssertEqual(
            try FieldAllowList.violations(in: json, for: ActivitySummary.self), ["distanceKm"])
    }

    func testTopLevelArrayIsCheckedPerElement() throws {
        let data = try Samples.encode([Samples.summary, Samples.summary])
        XCTAssertEqual(try FieldAllowList.violations(in: data, for: ActivitySummary.self), [])
    }

    func testEmptyContainersOfAllowedFieldsPass() throws {
        let json = Data(#"{"userID":"x","displayName":"A","skills":[],"countries":[]}"#.utf8)
        XCTAssertEqual(try FieldAllowList.violations(in: json, for: PublicProfile.self), [])
    }

    func testUnknownEmptyContainerIsReported() throws {
        let json = Data(#"{"userID":"x","history":[]}"#.utf8)
        XCTAssertEqual(
            try FieldAllowList.violations(in: json, for: PublicProfile.self), ["history"])
    }

    func testLooksLikeCoordinate() {
        for path in ["lat", "meetingPoint.longitude", "a[].Location", "geohash", "x", "distanceKm"]
        {
            XCTAssertTrue(FieldAllowList.looksLikeCoordinate(path), path)
        }
        for path in ["title", "region", "homeRegion", "countries[]", "description"] {
            XCTAssertFalse(FieldAllowList.looksLikeCoordinate(path), path)
        }
    }
}
