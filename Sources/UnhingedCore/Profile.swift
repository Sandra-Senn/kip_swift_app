/// One activity a user does, with their experience in it.
public struct ActivitySkill: Hashable, Codable, Sendable {
    public var kind: ActivityKind
    public var level: ExperienceLevel

    public init(kind: ActivityKind, level: ExperienceLevel) {
        self.kind = kind
        self.level = level
    }
}

/// Request body to create or change your own profile.
///
/// It has no region field: the home region is computed by the server from a
/// transient position (Phase 3), never chosen or sent as coordinates.
public struct ProfileUpdate: Hashable, Codable, Sendable {
    public var displayName: String
    public var skills: [ActivitySkill]
    public var countries: [CountryCode]

    public init(displayName: String, skills: [ActivitySkill], countries: [CountryCode]) {
        self.displayName = displayName
        self.skills = skills
        self.countries = countries
    }

    /// Returns a trimmed copy, or throws every problem found.
    ///
    /// Each activity may appear once, each country once.
    public func validated() throws(ValidationFailure) -> ProfileUpdate {
        var check = Validator()
        let name = check.text(displayName, field: "displayName", length: Limits.displayName)

        if Set(skills.map(\.kind)).count != skills.count {
            check.add("skills", .duplicate)
        }
        if countries.count > Limits.maxCountries {
            check.add("countries", .tooMany(max: Limits.maxCountries))
        }
        if Set(countries).count != countries.count {
            check.add("countries", .duplicate)
        }

        try check.finish()
        return ProfileUpdate(displayName: name, skills: skills, countries: countries)
    }
}

/// Your own profile, as returned to you.
public struct Profile: Hashable, Codable, Sendable, AllowListedResponse {
    public var userID: UserID
    public var displayName: String
    public var skills: [ActivitySkill]
    public var countries: [CountryCode]
    /// Your released region cell, once the server has computed one.
    public var homeRegion: RegionCellID?

    public init(
        userID: UserID, displayName: String, skills: [ActivitySkill],
        countries: [CountryCode], homeRegion: RegionCellID?
    ) {
        self.userID = userID
        self.displayName = displayName
        self.skills = skills
        self.countries = countries
        self.homeRegion = homeRegion
    }

    /// What other users may see of this profile.
    public var publicView: PublicProfile {
        PublicProfile(
            userID: userID, displayName: displayName, skills: skills, countries: countries)
    }

    public static let allowedFieldPaths: Set<String> = [
        "userID", "displayName", "skills[].kind", "skills[].level", "countries[]",
        "homeRegion",
    ]
}

/// Another user's profile. It has no region, so profiles cannot be used to
/// locate people.
public struct PublicProfile: Hashable, Codable, Sendable, AllowListedResponse {
    public var userID: UserID
    public var displayName: String
    public var skills: [ActivitySkill]
    public var countries: [CountryCode]

    public init(
        userID: UserID, displayName: String, skills: [ActivitySkill], countries: [CountryCode]
    ) {
        self.userID = userID
        self.displayName = displayName
        self.skills = skills
        self.countries = countries
    }

    public static let allowedFieldPaths: Set<String> = [
        "userID", "displayName", "skills[].kind", "skills[].level", "countries[]",
    ]
}

/// The signed-in account. `profile` is nil until onboarding is finished.
public struct User: Hashable, Codable, Sendable, AllowListedResponse {
    public var id: UserID
    public var profile: Profile?

    public init(id: UserID, profile: Profile?) {
        self.id = id
        self.profile = profile
    }

    public static let allowedFieldPaths: Set<String> =
        Set(["id"]).union(FieldAllowList.nest(Profile.allowedFieldPaths, under: "profile"))
}
