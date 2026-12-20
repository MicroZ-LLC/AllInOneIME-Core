import Foundation

public struct KeyEchoes: Equatable, Sendable {
    public static let kept = 64

    public static let window: TimeInterval = 2

    public static let held: UInt = 0x1E_0000

    public struct Key: Equatable, Sendable {
        public var keyCode: UInt16
        public var characters: String
        public var modifiers: UInt
        public var isRepeat: Bool
        public var timestamp: TimeInterval

        public init(keyCode: UInt16, characters: String, modifiers: UInt, isRepeat: Bool = false, timestamp: TimeInterval) {
            self.keyCode = keyCode
            self.characters = characters
            self.modifiers = modifiers
            self.isRepeat = isRepeat
            self.timestamp = timestamp
        }

        func isLike(_ other: Key) -> Bool {
            keyCode == other.keyCode && modifiers & KeyEchoes.held == other.modifiers & KeyEchoes.held
        }
    }

    private struct Answered: Equatable, Sendable {
        var key: Key
        var came: TimeInterval
        var handled: Bool
        var awaited = false
    }

    private var answered: [Answered] = []

    public init() {}

    public mutating func copy(of key: Key, now: TimeInterval, atTap: Bool = false) -> Bool? {
        original(of: key, now: now, atTap: atTap)?.handled
    }

    public mutating func original(of key: Key, now: TimeInterval, atTap: Bool = false) -> (key: Key, handled: Bool)? {
        forget(now)
        guard !atTap else { return nil }
        if Self.keepable(key, now: now), let index = answered.lastIndex(where: { $0.key == key }) {
            answered[index].awaited = false
            return (answered[index].key, answered[index].handled)
        }
        guard let index = answered.firstIndex(where: { $0.awaited && $0.key.isLike(key) }) else { return nil }
        answered[index].awaited = false
        let first = answered[index]
        if Self.keepable(key, now: now) {
            answered.append(Answered(key: key, came: now, handled: first.handled), keepingLast: Self.kept)
        }
        return (first.key, first.handled)
    }

    public mutating func answered(_ key: Key, now: TimeInterval, handled: Bool, atTap: Bool = false) {
        forget(now)
        let awaited = atTap && !handled
        guard awaited || Self.keepable(key, now: now) else { return }
        answered.append(Answered(key: key, came: now, handled: handled, awaited: awaited), keepingLast: Self.kept)
    }

    private mutating func forget(_ now: TimeInterval) {
        answered.removeAll { $0.came > now || now - $0.came > Self.window }
    }

    private static func keepable(_ key: Key, now: TimeInterval) -> Bool { key.timestamp > 0 && key.timestamp <= now }
}
