import Foundation

public struct ReplacementUndo: Equatable, Sendable {
    public enum Seen: Equatable, Sendable { case asBefore, selected, short(by: Int), elsewhere }

    public var original: String
    public var put: String
    public var start: Int

    public init(original: String, put: String, start: Int) {
        (self.original, self.put, self.start) = (original, put, start)
    }

    func isStillPut(read: (Range<Int>) -> String?) -> Bool { !original.isEmpty && read(range(of: put)) == put }

    public func seen(selected: Range<Int>?, read: (Range<Int>) -> String?) -> Seen {
        let restored = range(of: original), putEnd = range(of: put).upperBound
        guard let selected else { return .elsewhere }
        let isBack = read(restored) == original
        if isStillPut(read: read), !(isBack && original.hasPrefix(put)) { return selected == putEnd..<putEnd ? .asBefore : .elsewhere }
        guard isBack, restored.lowerBound <= selected.lowerBound, selected.upperBound <= restored.upperBound else { return .elsewhere }
        if selected.isEmpty { return selected.lowerBound == restored.upperBound ? .elsewhere : .short(by: restored.upperBound - selected.lowerBound) }
        return selected.upperBound == restored.upperBound ? .selected : .elsewhere
    }

    private func range(of text: String) -> Range<Int> { start..<start + text.utf16.count }
}
