import Foundation

public struct ReplacementUndo: Equatable, Sendable {
    public var original: String
    public var put: String
    public var start: Int

    public init(original: String, put: String, start: Int) {
        (self.original, self.put, self.start) = (original, put, start)
    }

    public func isStillPut(read: (Range<Int>) -> String?) -> Bool { !original.isEmpty && read(range(of: put)) == put }

    public func caret(selected: Range<Int>?, read: (Range<Int>) -> String?) -> Int? {
        let restored = range(of: original), end = restored.upperBound
        guard let selected, selected != end..<end, restored.lowerBound <= selected.lowerBound, selected.upperBound <= end,
            read(restored) == original, original.hasPrefix(put) || !isStillPut(read: read)
        else { return nil }
        return end
    }

    private func range(of text: String) -> Range<Int> { start..<start + text.utf16.count }
}
