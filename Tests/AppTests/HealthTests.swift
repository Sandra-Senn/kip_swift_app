import XCTVapor

@testable import App

final class HealthTests: XCTestCase {
    func testHealthReturnsOk() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await app.test(.GET, "health") { res async in
                XCTAssertEqual(res.status, .ok)
                XCTAssertContains(res.body.string, "\"status\":\"ok\"")
            }
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}
