import Fluent
import UnhingedCore
import Vapor

/// Your own profile and account (step 15). The routes act on the signed-in
/// user and take no user ID, so there is no ID another user could guess.
///
/// - `PUT /me/profile` with `ProfileUpdate` → `Profile`. Creates the profile
///   on first use (onboarding) and replaces it afterwards. 422 with
///   `ValidationErrorResponse` if a field is invalid or has a restricted term.
/// - `DELETE /me` → 204. Deletes the account and everything that belongs to
///   it (nDSG, exposé appendix D), see `deleteAccount`.
struct ProfileController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let me = routes.grouped("me")
            .grouped(SessionAuthenticator(), AuthenticatedUser.guardMiddleware())
        me.put("profile", use: saveProfile)
        me.delete(use: deleteAccount)
    }

    @Sendable
    func saveProfile(request: Request) async throws -> Profile {
        let update = try request.content.decode(ProfileUpdate.self).validated()
        // Profile text is public: a restricted term refuses it (rule 2).
        try request.application.contentFilter.refuseRestrictedTerms(in: update)
        let userID = try request.user.id.rawValue

        try await request.db.transaction { db in
            guard let user = try await UserModel.find(userID, on: db) else {
                throw Abort(.unauthorized)
            }
            user.displayName = update.displayName
            user.countries = update.countries.map(\.rawValue)
            // The home cell is set by the region mechanism only.
            try await user.save(on: db)

            try await UserSkillModel.query(on: db).filter(\.$user.$id == userID).delete()
            for skill in update.skills {
                try await UserSkillModel(userID: userID, skill: skill).create(on: db)
            }
        }

        guard let profile = try await loadUser(userID, on: request.db).profile else {
            throw Abort(.internalServerError)
        }
        return profile
    }

    /// Deletes the signed-in account. The foreign keys cascade from `users`,
    /// so one delete removes the skills, sign-in identities, every session
    /// (all devices are signed out), memberships, chat messages, flag
    /// reviews, and the activities the user organises together with their
    /// members and chat. Signing in again later starts a new, empty account.
    @Sendable
    func deleteAccount(request: Request) async throws -> HTTPStatus {
        try await UserModel.query(on: request.db)
            .filter(\.$id == (try request.user.id.rawValue))
            .delete()
        return .noContent
    }
}

extension Profile: Content {}
