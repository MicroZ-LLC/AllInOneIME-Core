import Foundation

public struct FocusAnimation: Equatable, Sendable {
    public static let duration: Double = 0.11

    public private(set) var target: Double
    private var origin: Double
    private var start: Double

    public init(at position: Double) {
        target = position
        origin = position
        start = 0
    }

    public func isMoving(at time: Double) -> Bool {
        origin != target && time < start + Self.duration
    }

    public func position(at time: Double) -> Double {
        guard isMoving(at: time) else { return target }
        let progress = max(0, (time - start) / Self.duration)
        let remaining = 1 - progress
        let eased = 1 - remaining * remaining * remaining
        return origin + (target - origin) * eased
    }

    public mutating func move(to newTarget: Double, at time: Double) {
        origin = position(at: time)
        target = newTarget
        start = time
    }

    public mutating func jump(to newTarget: Double) {
        origin = newTarget
        target = newTarget
    }
}
