import Foundation
import AllInOneIMECore
@testable import AllInOneIMEWire

enum WindowsApp: CaseIterable, Sendable {
    case notepad, tellsNothing, terminal

    var process: String { self == .terminal ? "windowsterminal.exe" : "notepad.exe" }

    func profile(in scenario: HostCase) -> HostProfile? {
        switch self {
        case .notepad: scenario.profiles.sorted().first { !$0.tellsNothing }
        case .tellsNothing: scenario.profiles.first { $0 == .tellsnothing }
        case .terminal: scenario.profiles.first { $0 == .terminal }
        }
    }
}

struct WindowsHostField {
    private(set) var text = ""
    private(set) var selection = 0..<0
    private(set) var ledger = CommitLedger()

    var caret: Int { selection.upperBound }

    init(_ markup: FieldMarkup = FieldMarkup(text: "", caret: 0)) {
        text = markup.text
        selection = markup.selection ?? (markup.caret ?? text.utf16.count).cursor
        ledger.reset(to: text)
    }

    var context: WireContext {
        let all = text as NSString
        return WireContext(
            sel: [selection.lowerBound, selection.upperBound],
            before: String(all.substring(to: selection.lowerBound).suffix(FieldLimits.maxContextBefore)),
            after: all.substring(from: selection.upperBound), selText: all.substring(with: NSRange(selection)))
    }

    mutating func replace(_ range: Range<Int>, with new: String) {
        let all = text as NSString
        ledger.take(all.substring(with: NSRange(range)))
        ledger.put(new)
        text = all.replacingCharacters(in: NSRange(range), with: new)
        selection = (range.lowerBound + new.utf16.count).cursor
    }

    mutating func commit(_ new: String, before: Int, after: Int) {
        replace(max(selection.lowerBound - before, 0)..<min(selection.upperBound + after, text.utf16.count), with: new)
    }

    mutating func click(at offset: Int) { selection = min(max(offset, 0), text.utf16.count).cursor }

    mutating func takes(_ key: NamedKey, text typed: String, held: Set<Key.ModifierKind>) {
        if held.contains(.control), case .character("a") = key { return selection = 0..<text.utf16.count }
        guard held.isDisjoint(with: [.control, .option, .command]) else { return }
        switch key {
        case .backspace: delete(forward: false)
        case .forwardDelete: delete(forward: true)
        case .enter: replace(selection, with: "\n")
        case .tab: replace(selection, with: "\t")
        case .left: click(at: caret - 1)
        case .right: click(at: caret + 1)
        case .up, .home, .pageUp: click(at: 0)
        case .down, .end, .pageDown: click(at: text.utf16.count)
        case .character, .space: replace(selection, with: typed)
        case .escape, .function: break
        }
    }

    private mutating func delete(forward: Bool) {
        let near = forward ? caret..<min(caret + 1, text.utf16.count) : max(caret - 1, 0)..<caret
        let range = selection.isEmpty ? near : selection
        guard !range.isEmpty else { return }
        let whole = (text as NSString).rangeOfComposedCharacterSequences(for: NSRange(range))
        replace(whole.location..<whole.location + whole.length, with: "")
    }
}

extension Int {
    fileprivate var cursor: Range<Int> { self..<self }
}
