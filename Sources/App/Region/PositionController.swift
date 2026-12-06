import Fluent
import RegionKit
import UnhingedCore
import Vapor

/// `PUT /me/position` with `PositionUpdate` → `RegionRelease` (step 28;
/// exposé Appendix G, steps 1–4).
///
/// The app sends its position when it opens or the region changes. The
/// server turns it into the user's released cell (sticky release) and keeps
/// only the cell and its epoch. The position itself is never stored, logged
/// or returned, and errors do not repeat it.
///
/// The route counts against the region query budget: every call can draw a
/// new cell, and many draws for one place could be averaged (attack A3).
struct PositionController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.grouped("me")
            .grouped(
                SessionAuthenticator(), AuthenticatedUser.guardMiddleware(),
                QueryBudgetMiddleware()
            )
            .put("position", use: updatePosition)
    }

    @Sendable
    func updatePosition(request: Request) async throws -> RegionRelease {
        let update = try request.content.decode(PositionUpdate.self).validated()
        let userID = try request.user.id.rawValue
        let regions = request.application.regions

        guard let user = try await UserModel.find(userID, on: request.db) else {
            throw Abort(.unauthorized)
        }
        let release: Release
        do {
            let position = try GeoPoint(latitude: update.latitude, longitude: update.longitude)
            release = try regions.stickyRelease.release(
                position, user: userID, edge: regions.edge,
                previous: regions.currentRelease(of: user))
        } catch {
            // Validation already accepted the range, so this is a place the
            // projections do not cover. Name the fields, not the values.
            throw ValidationFailure(errors: [
                FieldError("latitude", .outOfRange), FieldError("longitude", .outOfRange),
            ])
        }

        user.homeCell = release.cell.id
        user.homeEpoch = release.epoch
        try await user.save(on: request.db)

        guard let region = RegionCellID(release.cell.id) else {
            throw Abort(.internalServerError)
        }
        return RegionRelease(region: region)
    }
}

extension RegionRelease: Content {}
