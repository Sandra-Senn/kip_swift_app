/// Types shared by the iOS app, the backend and the agent harness.
///
/// Requests (`ProfileUpdate`, `NewActivity`, `NewChatMessage`) carry a
/// `validated()` method that both sides run. Responses conform to
/// `AllowListedResponse`, so every field the API may return is listed
/// explicitly (test V1).
public enum UnhingedCore {
    /// API version the client and server agree on.
    public static let apiVersion = "v1"
}
