import Foundation

public struct CapsLockCopies: Equatable, Sendable {
    private var seenOnAt: TimeInterval?

    public init() {}

    public mutating func lockSeenOn(at time: TimeInterval) {
        seenOnAt = max(seenOnAt ?? time, time)
    }

    public mutating func isCopy(saysOn: Bool, lockOn: Bool, timestamp: TimeInterval, now: TimeInterval) -> Bool {
        if lockOn {
            lockSeenOn(at: min(now, timestamp))
            return false
        }
        guard saysOn, let seenOnAt else { return false }
        return seenOnAt < timestamp
    }
}
