import UnhingedCore
import Vapor

func routes(_ app: Application) throws {
    app.get("health") { _ in
        ["status": "ok", "api": UnhingedCore.apiVersion]
    }
}
