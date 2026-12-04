import Foundation

/// A response type whose JSON fields are listed explicitly (exposé V1 and
/// Appendix G step 6: "only allow-listed fields are returned").
///
/// Field paths use "." for nested objects and "[]" for array elements,
/// e.g. "skills[].kind" or "countries[]".
public protocol AllowListedResponse: Encodable {
    static var allowedFieldPaths: Set<String> { get }
    /// The only paths that may hold a coordinate: those of a meeting point,
    /// which is a place, never a user's position. Empty by default.
    static var allowedCoordinatePaths: Set<String> { get }
}

extension AllowListedResponse {
    public static var allowedCoordinatePaths: Set<String> { [] }
}

/// Checks JSON responses against a type's allow-list. Used by the tests and,
/// in Phase 5, by the agent harness on live API responses.
public enum FieldAllowList {
    /// Key names that suggest a position or a distance, matched
    /// case-insensitively against the last key of each path: exact names,
    /// and fragments anywhere in the key ("distanceKm", "userLatitude").
    /// A false positive only means a field needs a different name.
    static let exactCoordinateKeys: Set<String> = ["lat", "lng", "lon", "long", "x", "y"]
    static let coordinateKeyFragments = [
        "latitude", "longitude", "coordinate", "coordinates", "distance", "position",
        "location", "geohash", "accuracy", "altitude", "bearing",
    ]

    /// Prefixes every path in `paths` with `key` (for nested types).
    public static func nest(_ paths: Set<String>, under key: String) -> Set<String> {
        Set(paths.map { $0.hasPrefix("[]") ? key + $0 : key + "." + $0 })
    }

    /// All field paths in a JSON document. Empty objects and arrays count
    /// as a path of their own. For a top-level array, the paths of its
    /// elements are returned without a "[]" prefix.
    public static func fieldPaths(inJSON data: Data) throws -> Set<String> {
        let root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var paths = Set<String>()
        if let elements = root as? [Any] {
            for element in elements { collect(element, path: "", into: &paths) }
        } else {
            collect(root, path: "", into: &paths)
        }
        paths.remove("")
        return paths
    }

    /// Paths in `data` that `type` does not allow, plus coordinate-like
    /// paths outside `type`'s allowed coordinate paths. Empty means the
    /// response passes. Works for a single object and for an array of them.
    public static func violations<T: AllowListedResponse>(
        in data: Data, for type: T.Type
    ) throws -> [String] {
        let allowed = T.allowedFieldPaths
        var found = Set<String>()
        for path in try fieldPaths(inJSON: data) {
            if !isAllowed(path, by: allowed) {
                found.insert(path)
            }
            if looksLikeCoordinate(path) && !T.allowedCoordinatePaths.contains(path) {
                found.insert(path)
            }
        }
        return found.sorted()
    }

    /// True if the last key in `path` names a position or a distance.
    public static func looksLikeCoordinate(_ path: String) -> Bool {
        let lastKey = path.split(separator: ".").last.map(String.init) ?? path
        let key = lastKey.replacingOccurrences(of: "[]", with: "").lowercased()
        return exactCoordinateKeys.contains(key)
            || coordinateKeyFragments.contains(where: { key.contains($0) })
    }

    /// A path is allowed if it is listed, or if it is a container (object
    /// or array) of a listed path, which is what an empty container looks like.
    private static func isAllowed(_ path: String, by allowed: Set<String>) -> Bool {
        allowed.contains(path)
            || allowed.contains { $0.hasPrefix(path + ".") || $0.hasPrefix(path + "[]") }
    }

    private static func collect(_ value: Any, path: String, into paths: inout Set<String>) {
        if let object = value as? [String: Any] {
            if object.isEmpty { paths.insert(path) }
            for (key, child) in object {
                collect(child, path: path.isEmpty ? key : path + "." + key, into: &paths)
            }
        } else if let array = value as? [Any] {
            if array.isEmpty { paths.insert(path) }
            for child in array { collect(child, path: path + "[]", into: &paths) }
        } else {
            paths.insert(path)
        }
    }
}

/// JSON settings shared by client and server: ISO 8601 dates, sorted keys.
public enum UnhingedJSON {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
