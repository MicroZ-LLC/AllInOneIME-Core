public struct RepeatedPick: Sendable {
    private var lastPicked: String?
    private var lastUndone: String?

    public init() {}

    public mutating func picked(_ text: String) {
        if text != lastUndone { lastUndone = nil }
        lastPicked = text
    }

    public mutating func typedOn() { lastPicked = nil }

    public mutating func deletingKeepsItLearned() -> Bool {
        guard let deleted = lastPicked else { return false }
        lastPicked = nil
        if deleted == lastUndone { return true }
        lastUndone = deleted
        return false
    }
}
