import Foundation

public struct ReplacementUndo: Equatable, Sendable {
    public enum Seen: Equatable, Sendable { case untold, selected, short(by: Int), elsewhere }

    public var original: String
    public var put: String
    public var start: Int

    public init(original: String, put: String, start: Int) {
        (self.original, self.put, self.start) = (original, put, start)
    }

    public func isJustPut(selected: Range<Int>?, read: (Range<Int>) -> String?) -> Bool {
        !original.isEmpty && selected == caretBehindPut && read(range(of: put)) == put
    }

    public func isAtTheEnd(read: (Range<Int>) -> String?) -> Bool {
        (read(caretBehindPut.upperBound..<caretBehindPut.upperBound + 1) ?? "").isEmpty
    }

    public func seen(selected: Range<Int>?, read: (Range<Int>) -> String?) -> Seen {
        let restored = range(of: original), isBack = read(restored) == original
        guard let selected else { return .elsewhere }
        if selected == caretBehindPut { return isBack || read(range(of: put)) == put ? .untold : .elsewhere }
        guard isBack, restored.lowerBound <= selected.lowerBound, selected.upperBound <= restored.upperBound else { return .elsewhere }
        if selected.isEmpty { return selected.lowerBound == restored.upperBound ? .elsewhere : .short(by: restored.upperBound - selected.lowerBound) }
        return selected.upperBound == restored.upperBound ? .selected : .elsewhere
    }

    private var caretBehindPut: Range<Int> {
        let end = range(of: put).upperBound
        return end..<end
    }

    private func range(of text: String) -> Range<Int> { start..<start + text.utf16.count }
}
