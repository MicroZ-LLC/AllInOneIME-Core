import Foundation

public struct ModifierEchoes: Equatable, Sendable {
    public static let kept = 64

    public static let window: TimeInterval = 5

    private struct Change: Hashable, Sendable {
        var keyCode: UInt16
        var flags: UInt
    }

    private var latest: [Change: TimeInterval] = [:]

    public init() {}

    public mutating func isEcho(keyCode: UInt16, flags: UInt, timestamp: TimeInterval, now: TimeInterval) -> Bool {
        guard timestamp > 0, timestamp <= now else { return false }
        let change = Change(keyCode: keyCode, flags: flags)
        if let last = latest[change], timestamp <= last { return last - timestamp <= Self.window }
        latest[change] = timestamp
        if latest.count > Self.kept, let oldest = latest.min(by: { $0.value < $1.value }) { latest[oldest.key] = nil }
        return false
    }
}

public struct TakenModifierChanges: Equatable, Sendable {
    public static let kept = 32

    private var times: [TimeInterval] = []

    public init() {}

    public mutating func take(at timestamp: TimeInterval) {
        guard !times.contains(timestamp) else { return }
        times.append(timestamp)
        if times.count > Self.kept { times.removeFirst(times.count - Self.kept) }
    }

    public func took(at timestamp: TimeInterval) -> Bool {
        times.contains(timestamp)
    }
}
