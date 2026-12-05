#if TESTING
    import Foundation
    import RegionKit
    import Vapor

    /// A clock and RNG seed the test control plane can set, so the agent
    /// harness and XCTVapor tests get a fixed time and deterministic region
    /// noise (exposé Appendix H: seeded randomness and clock). It conforms to
    /// RegionKit's `TestControlPlane`, which the region mechanism calls on
    /// every release. Exists only in debug builds (`TESTING`).
    final class TestClock: TestControlPlane, @unchecked Sendable {
        private let lock = NSLock()
        private var currentTime: Date
        private var seed: UInt64

        init(now: Date = Date(), seed: UInt64 = 0) {
            self.currentTime = now
            self.seed = seed
        }

        func now() -> Date {
            lock.lock()
            defer { lock.unlock() }
            return currentTime
        }

        func makeGenerator() -> any RandomNumberGenerator {
            lock.lock()
            defer { lock.unlock() }
            return SplitMix64(seed: seed)
        }

        func set(now: Date) {
            lock.lock()
            defer { lock.unlock() }
            currentTime = now
        }

        func set(seed: UInt64) {
            lock.lock()
            defer { lock.unlock() }
            self.seed = seed
        }

        func reset() {
            lock.lock()
            defer { lock.unlock() }
            currentTime = Date()
            seed = 0
        }
    }

    /// A small, seedable PRNG (Vigna's SplitMix64), for deterministic region
    /// noise in tests. Not cryptographic; test-only.
    struct SplitMix64: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    extension Application {
        private struct TestClockKey: StorageKey {
            typealias Value = TestClock
        }

        /// The test clock, set in `configure` under `TESTING`.
        var testClock: TestClock {
            get {
                guard let clock = storage[TestClockKey.self] else {
                    fatalError("The test clock is not configured; call configure(_:) first")
                }
                return clock
            }
            set { storage[TestClockKey.self] = newValue }
        }
    }
#endif
