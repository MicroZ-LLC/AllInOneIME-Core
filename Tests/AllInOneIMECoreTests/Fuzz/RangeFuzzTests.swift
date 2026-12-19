import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Plan row 14 (G9), the range math: what an app reports of its field (a selection's range and text, the caret, the
// character before it, the text around it), and what a shell's panel reports back (a row picked, a caret placed), is
// whatever the app or the shell says: a range past the text's end, one near Int.max or below 0, a selection's text that
// isn't the text at its range, text in another normalization form, a lone surrogate (an NSString may hold one), a
// grapheme cut in half. Turning them into String indices and substrings never traps:
//  - `SessionText`'s selection math (`afterSelection`, `selectionNotReplaced` with a field that reads any range back,
//    `selectionUnchanged`) and its previews;
//  - the panel's line editor (`LineEditor`: a caret placed anywhere, text with marks that join the one before);
//  - the text scanners that turn NSRange matches into String ranges (`Redaction`, `ReminderParser`);
//  - a field's session itself (`InputSession` through `FakeHost`): keys with what the field says made up, the field's
//    and the selection's answers made up, rows picked, scrolled, deleted and the caret placed at any number.
// The Mac shell's own conversion of NSRange (FieldReading, FieldTextReading, PanelAnchor) is in the app's repository and
// isn't reached from here (see the report of row 14).
//
// Each run is in a child process (an exit test): a trap fails the test with the case and its input (FuzzKit.swift).

struct RangeFuzzTests {
    static let regularCases = 3000

    // MARK: - SessionText

    struct TextCase: CustomStringConvertible {
        var field: String
        var selection: Composer.Selection
        var result: String
        var now: Range<Int>?
        var app: String

        var description: String {
            "field \(field.debugDescription) selection \(selection.text.debugDescription) at \(String(describing: selection.range)) "
                + "result \(result.debugDescription) now \(String(describing: now)) app \(app)"
        }
    }

    static func textCase(_ g: inout SplitMix64) -> TextCase {
        let field = FuzzValues.foreignString(&g)
        let length = (field as NSString).length
        let range = g.oneIn(6) ? nil : FuzzValues.range(&g, length: length)
        var selected: String
        if let range, g.oneIn(2), range.lowerBound >= 0, range.upperBound <= length {
            // The text at its range (maybe half a surrogate pair or a grapheme), as a well-behaved field tells it.
            selected = (field as NSString).substring(with: NSRange(location: range.lowerBound, length: range.count))
        } else {
            selected = FuzzValues.foreignString(&g)
        }
        if g.oneIn(4) { selected = g.oneIn(2) ? selected.decomposedStringWithCanonicalMapping : selected.precomposedStringWithCanonicalMapping }
        var result = g.oneIn(2) ? selected + FuzzValues.string(&g) : FuzzValues.foreignString(&g)
        if g.oneIn(3) { result = g.oneIn(2) ? result.decomposedStringWithCanonicalMapping : result.precomposedStringWithCanonicalMapping }
        let now = g.oneIn(3) ? nil : (g.oneIn(2) ? range : FuzzValues.range(&g, length: length))
        return TextCase(field: field, selection: Composer.Selection(text: selected, range: range), result: result, now: now,
                        app: g.pick(["com.tencent.xinWeChat", "com.example.editor", "com.google.Chrome"]))
    }

    /// A field that reads back any range it is asked for, as a buggy app may: the text there, nothing past its end.
    static func read(_ field: String, _ range: Range<Int>) -> String? {
        let text = field as NSString
        guard range.lowerBound >= 0, range.upperBound <= text.length else { return nil }
        return text.substring(with: NSRange(location: range.lowerBound, length: range.count))
    }

    static func exerciseText(_ c: TextCase, index: Int, findings: Fuzz.Findings) {
        if let after = SessionText.afterSelection(c.result, c.selection) {
            // What goes in after the selection is the rest of the result, in its very units, at the selection's end.
            if Array(c.selection.text.utf16) + Array(after.text.utf16) != Array(c.result.utf16) || after.at != c.selection.range?.upperBound {
                findings.note("case \(index): afterSelection gave \(after) for \(c)")
            }
        }
        // (A selection starting below 0 traps it today: FuzzRegressionTests.)
        if Fuzz.includeKnown || (c.selection.range?.lowerBound ?? 0) >= 0 {
            _ = SessionText.selectionNotReplaced(c.selection, by: c.result) { read(c.field, $0) }
        }
        _ = SessionText.selectionUnchanged(c.now, reported: c.selection.range, in: FieldInfo(app: c.app))
        _ = SessionText.selectionPreview(c.field)
        _ = SessionText.preview(c.result)
        _ = SessionText.selectionPreview(c.selection.text, limit: 1)
    }

    @Test func theSelectionMathNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "SessionText fuzz") {
            Self.textChild()
        }
        Fuzz.report(result, name: "sessiontext", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases * 3), run: getpid()) {
            "\(Self.textCase(&$0))"
        }
    }

    static func textChild() {
        Fuzz.run("sessiontext", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases * 3), run: getppid()) { g, index, findings in
            Self.exerciseText(Self.textCase(&g), index: index, findings: findings)
        }
    }

    // MARK: - LineEditor

    enum EditorStep: CustomStringConvertible {
        case insert(String, LineEditor.Edit, limit: Int)
        case placeCaret(Int)
        case deleteBackward(LineEditor.Stride)
        case move(LineEditor.Stride, forward: Bool, extending: Bool)
        case selectAll, cut, undo, redo, deselect
        case shown(String?)

        var description: String {
            switch self {
            case let .insert(text, edit, limit): return "insert(\(text.debugDescription), \(edit), limit: \(limit))"
            case let .shown(text): return "shown(\(text?.debugDescription ?? "nil"))"
            case let .placeCaret(offset): return "placeCaret(\(offset))"
            case let .deleteBackward(stride): return "deleteBackward(\(stride))"
            case let .move(stride, forward, extending): return "move(\(stride), forward: \(forward), extending: \(extending))"
            case .selectAll: return "selectAll"
            case .cut: return "cut"
            case .undo: return "undo"
            case .redo: return "redo"
            case .deselect: return "deselect"
            }
        }
    }

    /// A line editor's text and steps, made from the case's numbers (the caret placed by a number near the text's
    /// length, in Characters, or an extreme one).
    static func limit(_ n: Int) -> Int { Fuzz.includeKnown || n >= Int.min / 2 ? n : 0 }

    static func editorCase(_ g: inout SplitMix64) -> (text: String, steps: [EditorStep]) {
        let text = FuzzValues.foreignString(&g)
        let steps = (0..<(1 + g.below(12))).map { _ -> EditorStep in
            switch g.below(11) {
            // (A limit near Int.min traps `insert` today: FuzzRegressionTests. Its callers pass a constant ≥ 0.)
            case 0, 1: return .insert(FuzzValues.foreignString(&g), g.pick([.typing, .deleting, .other]),
                                      limit: g.oneIn(3) ? Self.limit(FuzzValues.integer(&g)) : Int.max)
            case 2: return .placeCaret(FuzzValues.offset(&g, length: text.count))
            case 3: return .deleteBackward(g.pick([.character, .word, .line]))
            case 4: return .move(g.pick([.character, .word, .line]), forward: g.oneIn(2), extending: g.oneIn(2))
            case 5: return .selectAll
            case 6: return .cut
            case 7: return g.oneIn(2) ? .undo : .redo
            case 8: return .shown(g.oneIn(4) ? nil : FuzzValues.foreignString(&g))
            default: return .deselect
            }
        }
        return (text, steps)
    }

    static func runEditor(_ text: String, _ steps: [EditorStep]) {
        var editor = LineEditor(text)
        for step in steps {
            switch step {
            case let .insert(text, edit, limit): _ = editor.insert(text, as: edit, limit: limit)
            case let .placeCaret(offset): editor.placeCaret(at: offset)
            case let .deleteBackward(stride): _ = editor.deleteBackward(stride)
            case let .move(stride, forward, extending): editor.move(stride, forward: forward, extending: extending)
            case .selectAll: editor.selectAll()
            case .cut: _ = editor.cut()
            case .undo: _ = editor.undo()
            case .redo: _ = editor.redo()
            case .deselect: editor.deselect()
            case let .shown(composing): _ = editor.shown(composing: composing)
            }
        }
    }

    @Test func theLineEditorNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "LineEditor fuzz") {
            Self.editorChild()
        }
        Fuzz.report(result, name: "lineeditor", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            let c = Self.editorCase(&$0)
            return "LineEditor(\(c.text.debugDescription)) then " + c.steps.map(\.description).joined(separator: "; ")
        }
    }

    static func editorChild() {
        Fuzz.run("lineeditor", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, _, _ in
            let c = Self.editorCase(&g)
            Self.runEditor(c.text, c.steps)
        }
    }

    // MARK: - Text scanners

    static let parser = ReminderParser(detect: { _ in [] })
    static let detectingParser = ReminderParser()

    static func scanText(_ g: inout SplitMix64) -> (text: String, words: [String], detect: Bool) {
        var text = FuzzValues.foreignString(&g)
        if g.oneIn(2) {
            text += g.pick([" 明天下午3点 开会", " tomorrow at 9pm", " 下周五", " in 2 hours", " 30分钟后", " alex@example.com",
                            " +1 415 555 0100", " 4111 1111 1111 1111", " sk-ant-0123456789abcdefghijklmnop", " 192.168.0.1",
                            " ::1", " 早8点", " 元旦", " 3点到5点"])
            text += FuzzValues.string(&g, pieces: 2)
        }
        var words = (0..<g.below(3)).map { _ in FuzzValues.string(&g, pieces: 2) }
        // (A word with a zero-width joiner, in a text with a ZWJ emoji, traps `hide` today: FuzzRegressionTests.)
        if !Fuzz.includeKnown { words = words.map { $0.replacingOccurrences(of: "\u{200D}", with: "") } }
        return (text, words, g.oneIn(50))
    }

    @Test func theTextScannersNeverTrap() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "text scanner fuzz") {
            Self.scanChild()
        }
        Fuzz.report(result, name: "textscan", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            let c = Self.scanText(&$0)
            return "text \(c.text.debugDescription) customWords \(c.words) detector \(c.detect)"
        }
    }

    static func scanChild() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        Fuzz.run("textscan", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, _, _ in
            let c = Self.scanText(&g)
            if var redaction = Redaction(RedactionSettings(enabled: true, customWords: c.words)) {
                let hidden = redaction.hide(c.text)
                _ = (redaction.scrub(c.text), redaction.restore(hidden), redaction.restore(String(hidden.prefix(c.text.count / 2)), complete: false))
            }
            _ = RedactionSettings.words(from: c.text)
            _ = (c.detect ? Self.detectingParser : Self.parser).parse(c.text, now: now)
        }
    }
}
