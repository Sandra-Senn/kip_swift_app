import Logging
import Vapor

/// A log handler that removes coordinates from every log event before
/// another handler writes it (step 24, exposé Appendix G: positions are
/// "never persisted or logged").
///
/// It keeps the metadata and the metadata provider itself, so provider
/// metadata (e.g. from task-locals) is scrubbed too, not only what the call
/// site passed. Errors attached to an event are replaced by their scrubbed
/// description.
public struct ScrubbingLogHandler: LogHandler {
    private var inner: any LogHandler
    public var metadata: Logger.Metadata
    public var metadataProvider: Logger.MetadataProvider?

    public init(wrapping inner: any LogHandler) {
        var inner = inner
        self.metadata = inner.metadata
        self.metadataProvider = inner.metadataProvider
        inner.metadata = [:]
        // Only when set: a handler without provider support warns on any set.
        if inner.metadataProvider != nil {
            inner.metadataProvider = nil
        }
        self.inner = inner
    }

    public var logLevel: Logger.Level {
        get { inner.logLevel }
        set { inner.logLevel = newValue }
    }

    public subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    public func log(event: LogEvent) {
        var merged = metadata
        if let provided = metadataProvider?.get() {
            merged.merge(provided) { _, new in new }
        }
        if let explicit = event.metadata {
            merged.merge(explicit) { _, new in new }
        }
        var scrubbed = event
        scrubbed.message = "\(CoordinateScrubber.scrub(event.message.description))"
        scrubbed.metadata = merged.isEmpty ? nil : CoordinateScrubber.scrub(merged)
        scrubbed.error = event.error.map {
            ScrubbedError(description: CoordinateScrubber.scrub(String(describing: $0)))
        }
        inner.log(event: scrubbed)
    }
}

/// Stands in for an error whose description had to be scrubbed.
struct ScrubbedError: Error, CustomStringConvertible {
    let description: String
}

extension LoggingSystem {
    /// Vapor's console logging, with every handler wrapped in a
    /// `ScrubbingLogHandler`. `Run` calls this instead of
    /// `bootstrap(from:)`; `PrivateLoggingTests` checks that it does.
    public static func bootstrapScrubbingCoordinates(from environment: inout Environment) throws {
        try bootstrap(from: &environment) { level in
            let console = Terminal()
            return { label in
                ScrubbingLogHandler(
                    wrapping: ConsoleLogger(label: label, console: console, level: level))
            }
        }
    }
}
