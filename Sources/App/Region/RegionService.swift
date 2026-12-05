import Fluent
import Foundation
import RegionKit
import Vapor

/// The region mechanism as the server uses it (exposé Appendix G): the
/// server key K, the sticky release and the cell edge. Read once at start-up.
struct RegionService: Sendable {
    let key: GridKey
    let stickyRelease: StickyRelease
    /// c. Fixed at c_min until users can choose a larger cell (ADR-0002).
    let edge = CellEdge.minimum

    init(key: GridKey) {
        self.key = key
        self.stickyRelease = StickyRelease(key: key)
    }

    /// Reads REGION_HMAC_KEY (base64, at least 32 bytes). It is required in
    /// production; elsewhere a fixed placeholder is used, so tests and local
    /// runs need no secret. The placeholder is public, so it hides nothing.
    static func fromEnvironment(_ environment: Environment) throws -> RegionService {
        if let base64 = Environment.get("REGION_HMAC_KEY"), !base64.isEmpty {
            guard let key = try? GridKey(base64: base64) else {
                throw DatabaseSettings.ConfigurationError.invalid("REGION_HMAC_KEY")
            }
            return RegionService(key: key)
        }
        if environment == .production {
            throw DatabaseSettings.ConfigurationError.missing("REGION_HMAC_KEY")
        }
        // "unhinged-development-region-key!"
        return RegionService(
            key: try GridKey(base64: "dW5oaW5nZWQtZGV2ZWxvcG1lbnQtcmVnaW9uLWtleSE="))
    }

    /// The epoch the server is in now.
    var currentEpoch: Int { Epoch.index(of: Date()) }

    /// The user's release if it is from the current epoch, otherwise nil: an
    /// old cell is not used for discover or new activities, because its grid
    /// and noise belong to an epoch that is over.
    func currentRelease(of user: UserModel) -> Release? {
        guard let id = user.homeCell, let epoch = user.homeEpoch, epoch == currentEpoch,
            let cell = Cell(id: id)
        else { return nil }
        return Release(cell: cell, epoch: epoch)
    }

    /// The user's current release, or 409 asking the app to send a position
    /// first (`PUT /me/position`).
    func requireCurrentRelease(of userID: UUID, on db: any Database) async throws -> Release {
        guard let user = try await UserModel.find(userID, on: db) else {
            throw Abort(.unauthorized)
        }
        guard let release = currentRelease(of: user) else {
            throw Abort(.conflict, reason: "Send your position first")
        }
        return release
    }
}

extension Application {
    private struct RegionServiceKey: StorageKey {
        typealias Value = RegionService
    }

    var regions: RegionService {
        get {
            guard let service = storage[RegionServiceKey.self] else {
                fatalError("The region service is not configured; call configure(_:) first")
            }
            return service
        }
        set { storage[RegionServiceKey.self] = newValue }
    }
}
