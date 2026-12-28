import Foundation

public struct RepeatedPick: Sendable {
    static let secondsLibrimeUndoesWithin = 3

    private var lastPicked: Int?
    private var lastPickedAt = 0
    private var lastUndone: Int?

    public init() {}

    public static func now() -> Int { Int(Date().timeIntervalSince1970) }

    public mutating func picked(_ text: String, at second: Int = RepeatedPick.now()) {
        let fingerprint = text.hashValue
        if fingerprint != lastUndone { lastUndone = nil }
        (lastPicked, lastPickedAt) = (fingerprint, second)
    }

    public mutating func typedOn() { lastPicked = nil }

    public mutating func deletingKeepsItLearned(at second: Int = RepeatedPick.now()) -> Bool {
        guard let deleted = lastPicked else { return false }
        lastPicked = nil
        guard second - lastPickedAt <= Self.secondsLibrimeUndoesWithin else { return false }
        if deleted == lastUndone { return true }
        lastUndone = deleted
        return false
    }
}
