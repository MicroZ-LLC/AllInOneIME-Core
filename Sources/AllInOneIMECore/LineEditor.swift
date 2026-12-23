import Foundation

public struct LineEditor: Equatable, Sendable {
    public enum Edit: Sendable {
        case typing
        case deleting
        case other
    }

    public enum Stride: Sendable {
        case character, word, line
    }

    struct State: Equatable, Sendable {
        var text: String
        var caret: Int
        var anchor: Int?
    }

    public private(set) var text: String
    public private(set) var caret: Int
    private(set) var anchor: Int?
    private var undoSteps: [State] = []
    private var redoSteps: [State] = []
    private var lastEdit: Edit?

    public init(_ text: String = "") {
        self.text = text
        caret = text.count
    }

    public var selection: Range<Int>? {
        guard let anchor, anchor != caret else { return nil }
        return min(anchor, caret)..<max(anchor, caret)
    }

    public var selectedText: String? {
        selection.map { String(characters(in: $0)) }
    }

    public var canUndo: Bool { !undoSteps.isEmpty }
    public var canRedo: Bool { !redoSteps.isEmpty }

    var insertion: Range<Int> { selection ?? caret..<caret }

    @discardableResult
    public mutating func insert(_ string: String, as edit: Edit, limit: Int = .max) -> Bool {
        let place = insertion
        let used = text.count - place.count
        let room = limit > used ? limit - used : 0
        let added = String(string.prefix(room))
        guard !added.isEmpty || !place.isEmpty else { return false }
        record(place.isEmpty ? edit : .other)
        replace(place, with: added)
        if !place.isEmpty { lastEdit = nil }
        return true
    }

    @discardableResult
    public mutating func deleteBackward(_ stride: Stride = .character) -> Bool {
        if let selection {
            record(.other)
            replace(selection, with: "")
            lastEdit = nil
            return true
        }
        let start: Int
        switch stride {
        case .character: start = caret - 1
        case .word: start = Self.wordStart(before: caret, in: Array(text))
        case .line: start = 0
        }
        guard start >= 0, start < caret else { return false }
        record(stride == .character ? .deleting : .other)
        replace(start..<caret, with: "")
        if stride != .character { lastEdit = nil }
        return true
    }

    @discardableResult
    public mutating func deleteForward() -> Bool {
        guard selection == nil else { return deleteBackward() }
        guard caret < text.count else { return false }
        record(.deleting)
        replace(caret..<caret + 1, with: "")
        return true
    }

    public mutating func cut() -> String? {
        guard let selection, let cut = selectedText else { return nil }
        record(.other)
        replace(selection, with: "")
        lastEdit = nil
        return cut
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let state = undoSteps.popLast() else { return false }
        redoSteps.append(current)
        restore(state)
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let state = redoSteps.popLast() else { return false }
        undoSteps.append(current)
        restore(state)
        return true
    }

    public mutating func move(_ stride: Stride, forward: Bool, extending: Bool) {
        lastEdit = nil
        if !extending, let selection {
            anchor = nil
            caret = forward ? selection.upperBound : selection.lowerBound
            if stride == .character { return }
        }
        let target: Int
        switch stride {
        case .character: target = forward ? caret + 1 : caret - 1
        case .word: target = forward ? Self.wordEnd(after: caret, in: Array(text)) : Self.wordStart(before: caret, in: Array(text))
        case .line: target = forward ? text.count : 0
        }
        place(min(max(target, 0), text.count), extending: extending)
    }

    public mutating func placeCaret(at offset: Int) {
        lastEdit = nil
        anchor = nil
        caret = min(max(offset, 0), text.count)
    }

    public mutating func selectAll() {
        lastEdit = nil
        anchor = 0
        caret = text.count
        if text.isEmpty { anchor = nil }
    }

    public mutating func deselect() {
        anchor = nil
    }

    public func shown(composing: String?) -> (text: String, caret: Int, selection: Range<Int>?) {
        guard let composing, !composing.isEmpty else { return (text, caret, selection) }
        let characters = Array(text), place = clamped(insertion)
        let shown = String(characters[..<place.lowerBound]) + composing + String(characters[place.upperBound...])
        return (shown, min(place.lowerBound + composing.count, shown.count), nil)
    }

    enum Kind: Equatable {
        case space, mark, word, ideograph
    }

    static func kind(_ c: Character) -> Kind {
        if c.isWhitespace { return .space }
        if Composer.isCJK(c) { return c.isPunctuation || c.isSymbol ? .mark : .ideograph }
        if c.isLetter || c.isNumber || c == "_" || c.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) { return .word }
        return .mark
    }

    static func wordStart(before offset: Int, in characters: [Character]) -> Int {
        var i = offset
        while i > 0, [.space, .mark].contains(kind(characters[i - 1])) { i -= 1 }
        guard i > 0 else { return 0 }
        let word = kind(characters[i - 1])
        while i > 0, kind(characters[i - 1]) == word { i -= 1 }
        return i
    }

    static func wordEnd(after offset: Int, in characters: [Character]) -> Int {
        var i = offset
        while i < characters.count, [.space, .mark].contains(kind(characters[i])) { i += 1 }
        guard i < characters.count else { return characters.count }
        let word = kind(characters[i])
        while i < characters.count, kind(characters[i]) == word { i += 1 }
        return i
    }

    private var current: State { State(text: text, caret: caret, anchor: anchor) }

    private func clamped(_ range: Range<Int>) -> Range<Int> {
        let count = text.count, lower = min(max(range.lowerBound, 0), count)
        return lower..<min(max(range.upperBound, lower), count)
    }

    private func indices(_ range: Range<Int>) -> Range<String.Index> {
        let range = clamped(range)
        let start = text.index(text.startIndex, offsetBy: range.lowerBound)
        return start..<text.index(start, offsetBy: range.count)
    }

    private func characters(in range: Range<Int>) -> Substring {
        text[indices(range)]
    }

    private mutating func record(_ edit: Edit) {
        if edit == .other || edit != lastEdit { undoSteps.append(current) }
        redoSteps.removeAll()
        lastEdit = edit
    }

    private mutating func replace(_ range: Range<Int>, with string: String) {
        let after = text.count - clamped(range).upperBound
        text.replaceSubrange(indices(range), with: string)
        caret = min(max(text.count - after, 0), text.count)
        anchor = nil
    }

    private mutating func place(_ offset: Int, extending: Bool) {
        if extending {
            anchor = anchor ?? caret
            caret = offset
            if anchor == caret { anchor = nil }
        } else {
            anchor = nil
            caret = offset
        }
    }

    private mutating func restore(_ state: State) {
        (text, caret, anchor) = (state.text, min(max(state.caret, 0), state.text.count), state.anchor)
        if let anchor, !(0...text.count).contains(anchor) || anchor == caret { self.anchor = nil }
        lastEdit = nil
    }
}
