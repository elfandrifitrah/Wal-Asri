import Foundation

/// Abstraction over wall-clock time for deterministic testing.
public protocol Clock: Sendable {
    var now: Date { get }
}

/// Production wall-clock implementation.
public struct SystemClock: Clock, Sendable {
    public init() {}
    public var now: Date { Date() }
}
