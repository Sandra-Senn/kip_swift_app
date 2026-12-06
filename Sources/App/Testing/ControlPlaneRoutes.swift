// The file name avoids the release-check markers (`TestControlPlane`): a
// release binary keeps source file paths even when the file compiles to
// nothing, so a file named for a marker fails `release-has-no-test-plane`
// (see `TestOnlySignIn.swift`, journal week of 2026-11-30).
#if TESTING
    import Fluent
    import Foundation
    import RegionKit
    import UnhingedCore
    import Vapor

    /// Test control plane (exposé Appendix H): reset data, set the clock and
    /// the region seed, and read ground truth. It exists only in debug builds
    /// (`TESTING`) and is registered only outside production, so the agent
    /// harness and tests can drive the server deterministically while a
    /// release build has none of it (rule 1; the release check guards the
    /// `_test` marker).
    ///
    /// - `POST /_test/reset` → 204: delete all data (every account cascades).
    /// - `POST /_test/clock` with `{"now":"<ISO8601>"}` → 204: set the clock
    ///   the region mechanism runs on (epoch, sticky release).
    /// - `POST /_test/seed` with `{"seed":<uint>}` → 204: set the region noise
    ///   seed, so releases are reproducible.
    /// - `GET /_test/truth/users/:userID` → `TestTruth`: a user's stored cell
    ///   and epoch, the server-side ground truth for the oracle.
    struct TestControlPlaneRoutes: RouteCollection {
        func boot(routes: any RoutesBuilder) throws {
            let test = routes.grouped("_test")
            test.post("reset", use: reset)
            test.post("clock", use: setClock)
            test.post("seed", use: setSeed)
            test.get("truth", "users", ":userID", use: userTruth)
        }

        @Sendable
        func reset(request: Request) async throws -> HTTPStatus {
            // Deleting every user cascades to skills, identities, sessions,
            // activities, members, chat, reviews and blocks.
            try await UserModel.query(on: request.db).delete()
            request.application.testClock.reset()
            return .noContent
        }

        @Sendable
        func setClock(request: Request) async throws -> HTTPStatus {
            struct Body: Content {
                var now: Date
            }
            request.application.testClock.set(now: try request.content.decode(Body.self).now)
            return .noContent
        }

        @Sendable
        func setSeed(request: Request) async throws -> HTTPStatus {
            struct Body: Content {
                var seed: UInt64
            }
            request.application.testClock.set(seed: try request.content.decode(Body.self).seed)
            return .noContent
        }

        @Sendable
        func userTruth(request: Request) async throws -> TestTruth {
            let userID = try request.parameters.require("userID", as: UUID.self)
            guard let user = try await UserModel.find(userID, on: request.db) else {
                throw Abort(.notFound)
            }
            return TestTruth(
                userID: UserID(userID),
                cell: user.homeCell.flatMap { RegionCellID($0) },
                epoch: user.homeEpoch)
        }
    }

    /// Ground truth about a user, revealed only by the test control plane:
    /// the stored region cell and the epoch it was drawn in.
    struct TestTruth: Content {
        var userID: UserID
        var cell: RegionCellID?
        var epoch: Int?
    }
#endif
