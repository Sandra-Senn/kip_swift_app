import UnhingedCore
import Vapor

/// Turns a `ValidationFailure` thrown by a handler into a 422 with every
/// field error (`ValidationErrorResponse`), so the client can mark all
/// invalid fields at once. Other errors pass through to Vapor's
/// `ErrorMiddleware`.
struct ValidationFailureMiddleware: AsyncMiddleware {
    func respond(
        to request: Request, chainingTo next: any AsyncResponder
    ) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch let failure as ValidationFailure {
            let response = Response(status: .unprocessableEntity)
            try response.content.encode(ValidationErrorResponse(failure))
            return response
        }
    }
}

extension ValidationErrorResponse: Content {}
