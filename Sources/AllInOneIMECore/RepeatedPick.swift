import Foundation

public struct RepeatedPick: Sendable {
    static let secondsLibrimeUndoesWithin = 3

    private var lastPicked: String?
    private var lastPickedAt = 0
    private var lastUndone: String?

    public init() {}

    public static func now() -> Int { Int(Date().timeIntervalSince1970) }

    public mutating func picked(_ text: String, at second: Int = RepeatedPick.now()) {
        if text != lastUndone { lastUndone = nil }
        (lastPicked, lastPickedAt) = (text, second)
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
