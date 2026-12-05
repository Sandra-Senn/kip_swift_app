import UnhingedCore
import Vapor

func routes(_ app: Application) throws {
    app.get("health") { _ in
        ["status": "ok", "api": UnhingedCore.apiVersion]
    }
    try app.register(collection: AuthController())
    try app.register(collection: ProfileController())

    #if TESTING
        if app.environment != .production {
            try app.register(collection: TestAuthProvider())
        }
    #endif
}
