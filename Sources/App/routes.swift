import UnhingedCore
import Vapor

func routes(_ app: Application) throws {
    app.get("health") { _ in
        ["status": "ok", "api": UnhingedCore.apiVersion]
    }
    try app.register(collection: AuthController())
    try app.register(collection: ProfileController())
    try app.register(collection: PositionController())
    try app.register(collection: ActivityController())
    try app.register(collection: ChatController())
    try app.register(collection: BlockController())
    try app.register(collection: AdminController())

    #if TESTING
        if app.environment != .production {
            try app.register(collection: TestAuthProvider())
            try app.register(collection: TestControlPlaneRoutes())
        }
    #endif
}
