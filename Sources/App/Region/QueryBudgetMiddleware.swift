import RegionKit
import Vapor

/// Region queries over the account's budget get 429 with Retry-After
/// (step 23, exposé attack A4). Put it behind `SessionAuthenticator` and
/// `AuthenticatedUser.guardMiddleware()` on every route that answers with
/// regions or activities by region (step 28), so anonymous requests are
/// refused before they spend anything.
///
/// Every query counts, also one that later fails validation: a prober
/// learns from failures too.
struct QueryBudgetMiddleware: AsyncMiddleware {
    func respond(
        to request: Request, chainingTo next: any AsyncResponder
    ) async throws -> Response {
        let account = try request.user.id.rawValue
        switch await request.application.regionQueryBudget.spend(account, at: Date()) {
        case .allowed:
            return try await next.respond(to: request)
        case .exhausted(let retryAfter):
            var headers = HTTPHeaders()
            headers.replaceOrAdd(name: .retryAfter, value: String(Int(retryAfter.rounded(.up))))
            throw Abort(.tooManyRequests, headers: headers)
        }
    }
}

extension Application {
    private struct RegionQueryBudgetKey: StorageKey {
        typealias Value = QueryBudget<UUID>
    }

    /// One budget per process, keyed by account. Set in `configure`.
    var regionQueryBudget: QueryBudget<UUID> {
        get {
            guard let budget = storage[RegionQueryBudgetKey.self] else {
                fatalError("Region query budget is not configured; call configure(_:) first")
            }
            return budget
        }
        set { storage[RegionQueryBudgetKey.self] = newValue }
    }
}
