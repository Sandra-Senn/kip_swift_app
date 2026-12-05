import Fluent
import RegionKit
import SQLKit
import UnhingedCore
import Vapor

/// Activities (step 28; exposé MVP 3 and Appendix G, steps 5 and 6).
///
/// - `POST /activities` with `NewActivity` → `ActivityDetail`. The organiser
///   pins the meeting point. 422 if a field is invalid or has a restricted
///   term (N4); 409 without a current region (send a position first) or
///   without a profile. The activity's region is the organiser's released
///   cell, never the meeting point.
/// - `GET /activities?reach=<metres>` → `ActivityList`: upcoming activities
///   whose organiser cell is within the reach of your cell (cell-set query),
///   in a pseudo-random order. 422 for a reach outside c…100 km; 409 without
///   a current region. Counts against the query budget.
/// - `GET /activities/:activityID` → `ActivityDetail`, members only.
/// - `PUT /activities/:activityID/membership` → `ActivityDetail`: join. Only
///   an upcoming activity you could discover at the largest reach; anything
///   else is 403, like an unknown activity, also without a current region. Counts against the query budget,
///   because the answer says whether the activity is in reach.
/// - `DELETE /activities/:activityID/membership` → 204: leave. Chat access
///   ends at once, because every chat route checks membership (P3). The
///   organiser cannot leave (409).
struct ActivityController: RouteCollection {
    static let membership: PathComponent = "membership"

    func boot(routes: any RoutesBuilder) throws {
        let signedIn = routes.grouped("activities")
            .grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
        signedIn.post(use: create)

        let budgeted = signedIn.grouped(QueryBudgetMiddleware())
        budgeted.get(use: discover)
        budgeted.put(":\(ActivityAccessMiddleware.parameter)", Self.membership, use: join)

        let member = signedIn.grouped(":\(ActivityAccessMiddleware.parameter)")
            .grouped(ActivityAccessMiddleware(role: .member))
        member.get(use: detail)
        member.delete(Self.membership, use: leave)
    }

    // MARK: Create

    @Sendable
    func create(request: Request) async throws -> ActivityDetail {
        let activity = try request.content.decode(NewActivity.self).validated(now: Date())
        try request.application.contentFilter.refuseRestrictedTerms(in: activity)
        let userID = try request.user.id.rawValue

        let release = try await request.application.regions.requireCurrentRelease(
            of: userID, on: request.db)
        guard let regionCell = RegionCellID(release.cell.id) else {
            throw Abort(.internalServerError)
        }
        let organiser = try await organiserProfile(userID, on: request.db)

        let model = ActivityModel(organiserID: userID, activity: activity, regionCell: regionCell)
        model.regionGeohash =
            try Geohash.index(of: release.cell, precision: CellSetQuery.indexPrecision).rawValue
        try await model.create(on: request.db)
        return ActivityDetail(activity: try model.summary(), organiser: organiser)
    }

    /// The organiser's public profile; 409 before onboarding, because
    /// members are shown who runs the activity.
    private func organiserProfile(_ userID: UUID, on db: any Database) async throws
        -> PublicProfile
    {
        guard let profile = try await loadUser(userID, on: db).profile else {
            throw Abort(.conflict, reason: "Finish your profile first")
        }
        return profile.publicView
    }

    // MARK: Discover

    @Sendable
    func discover(request: Request) async throws -> ActivityList {
        struct Query: Decodable {
            // A string, so a non-numeric reach is a 422 like any other bad
            // reach, not a 400 from a failed query decode.
            let reach: String?
        }
        let userID = try request.user.id.rawValue
        guard let text = try request.query.decode(Query.self).reach, let metres = Int(text),
            let reach = try? Reach(metres: metres)
        else {
            throw ValidationFailure(errors: [FieldError("reach", .outOfRange)])
        }
        let query = try await cellSetQuery(for: userID, reach: reach, on: request)
        // A blocked pair never see each other's activities (N1).
        let hidden = try await Blocks.hiddenFrom(userID, on: request.db)

        var found: [(id: UUID, activity: ActivityModel)] = []
        for activity in try await candidates(for: query, on: request.db) {
            guard !hidden.contains(activity.$organiser.id),
                try query.includes(try region(of: activity), organiser: activity.$organiser.id)
            else { continue }
            found.append((try activity.requireID(), activity))
        }
        return ActivityList(
            activities: try query.ordered(found, id: \.id).map { try $0.activity.summary() })
    }

    /// The query for the viewer's current cell. 422 if the reach is below
    /// the viewer's cell edge (the filter would be finer than the cloak).
    private func cellSetQuery(for userID: UUID, reach: Reach, on request: Request) async throws
        -> CellSetQuery
    {
        let regions = request.application.regions
        let release = try await regions.requireCurrentRelease(of: userID, on: request.db)
        do {
            return try CellSetQuery(
                key: regions.key, viewer: userID, cell: release.cell, reach: reach,
                epoch: release.epoch)
        } catch {
            throw ValidationFailure(errors: [FieldError("reach", .outOfRange)])
        }
    }

    /// Upcoming activities whose region index starts with one of the query's
    /// candidate geohashes. The candidates have one precision, at most the
    /// index precision, so one `left(…)` compares them all.
    private func candidates(for query: CellSetQuery, on db: any Database) async throws
        -> [ActivityModel]
    {
        let geohashes = try query.candidateGeohashes().map(\.rawValue)
        guard let precision = geohashes.first?.count else { return [] }
        let sql = db as! any SQLDatabase
        let ids = try await sql.select()
            .column("id")
            .from(ActivityModel.schema)
            .where(
                SQLFunction(
                    "left", args: SQLColumn("region_geohash"),
                    SQLLiteral.numeric("\(precision)")),
                .in, SQLBind.group(geohashes)
            )
            .where("starts_at", .greaterThan, Date())
            .all()
            .map { try $0.decode(column: "id", as: UUID.self) }
        guard !ids.isEmpty else { return [] }
        return try await ActivityModel.query(on: db).filter(\.$id ~~ ids).all()
    }

    private func region(of activity: ActivityModel) throws -> Cell {
        guard let cell = Cell(id: activity.regionCell) else {
            throw StoredValueError(
                table: ActivityModel.schema, column: "region_cell", value: activity.regionCell)
        }
        return cell
    }

    // MARK: Detail, join, leave

    @Sendable
    func detail(request: Request) async throws -> ActivityDetail {
        let activity = try request.activity
        try await Blocks.requireNotBlocked(
            try request.user.id.rawValue, fromOrganiserOf: activity, on: request.db)
        return ActivityDetail(
            activity: try activity.summary(),
            organiser: try await organiserProfile(activity.$organiser.id, on: request.db))
    }

    @Sendable
    func join(request: Request) async throws -> ActivityDetail {
        let userID = try request.user.id.rawValue
        guard let raw = request.parameters.get(ActivityAccessMiddleware.parameter),
            let activityID = UUID(uuidString: raw)
        else { throw Abort(.badRequest) }

        // Unknown, past or out of reach: the same 403, so join cannot be
        // used to learn which activities exist or how far away they are.
        guard let activity = try await ActivityModel.find(activityID, on: request.db),
            activity.startsAt > Date(),
            !(try await Blocks.blocked(userID, activity.$organiser.id, on: request.db))
        else { throw Abort(.forbidden) }

        if activity.$organiser.id != userID,
            !(try await ActivityAccess.isMember(userID, of: activityID, on: request.db))
        {
            // Without a current cell nothing is in reach, so this is 403 too.
            let regions = request.application.regions
            guard let user = try await UserModel.find(userID, on: request.db),
                let release = regions.currentRelease(of: user),
                let query = try? CellSetQuery(
                    key: regions.key, viewer: userID, cell: release.cell,
                    reach: try Reach(metres: Reach.maximumMetres), epoch: release.epoch),
                try query.includes(try region(of: activity), organiser: activity.$organiser.id)
            else { throw Abort(.forbidden) }
            try await ActivityMemberModel(activityID: activityID, userID: userID)
                .create(on: request.db)
        }
        return ActivityDetail(
            activity: try activity.summary(),
            organiser: try await organiserProfile(activity.$organiser.id, on: request.db))
    }

    @Sendable
    func leave(request: Request) async throws -> HTTPStatus {
        let activity = try request.activity
        let userID = try request.user.id.rawValue
        guard activity.$organiser.id != userID else {
            throw Abort(.conflict, reason: "The organiser cannot leave the activity")
        }
        try await ActivityMemberModel.query(on: request.db)
            .filter(\.$activity.$id == (try activity.requireID()))
            .filter(\.$user.$id == userID)
            .delete()
        return .noContent
    }
}

extension ActivityDetail: Content {}
extension ActivityList: Content {}
