import Foundation

public protocol WallClock: Sendable {
    var now: Date { get }
}

public struct SystemWallClock: WallClock {
    public init() {}
    public var now: Date { Date() }
}

public final class FixedWallClock: WallClock {
    private let time: Locked<Date>

    public init(_ now: Date) { time = Locked(initialState: now) }

    public var now: Date {
        get { time.withLock { $0 } }
        set { time.withLock { $0 = newValue } }
    }

    public func advance(by seconds: TimeInterval) { time.withLock { $0 += seconds } }
}
