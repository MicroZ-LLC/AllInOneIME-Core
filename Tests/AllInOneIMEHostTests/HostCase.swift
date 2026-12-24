import Foundation
import AllInOneIMECore

struct HostCase: Sendable {
    var name: String
    var profiles: [HostProfile]
    var language: HostLanguage
    var settings: [(key: String, value: String)] = []
    var steps: [HostStep]
}

enum HostLanguage: String, Sendable {
    case chinese, english
}

struct HostStep: Sendable {
    var line: Int
    var action: HostAction
    var only: Set<HostProfile>?

    func applies(to profile: HostProfile) -> Bool { only?.contains(profile) ?? true }
}

enum HostAction: Sendable, Equatable {
    case text(FieldMarkup)
    case type(String)
    case keys([KeySpec])
    case click(Int?)
    case focus(FocusChange)
    case switchSource(toABC: Bool)
    case appClears
    case wait(TimeInterval)
    case expect(HostExpectation)
}

enum FocusChange: String, Sendable {
    case away, back, other, otherfield, otherapp, closewindow
}

enum KeySpec: Sendable, Equatable {
    case tap(Key.ModifierKind)
    case capsLock
    case key(NamedKey, modifiers: [Key.ModifierKind])
}

enum NamedKey: Sendable, Equatable {
    case space, enter, escape, tab, backspace, forwardDelete, left, right, up, down, home, end, pageUp, pageDown
    case function(Int)
    case character(Character)
}

enum HostExpectation: Sendable, Equatable {
    case doc(FieldMarkup)
    case marked(String?)
    case preedit(String?, caret: Int?)
    case panel(shown: Bool)
    case language(HostLanguage)
    case contextBefore(String?)
    case contextAfter(String)
    case fallbackNone
    case switches(Int)
    case calls(HostCall, HostCallBudget)
    case nolost
}

enum HostCall: String, Sendable, CaseIterable {
    case length, selectedRange, markedRange, substring, total

    init?(scenarioName name: String) {
        let lowered = name.lowercased()
        let aliases = ["attributedsubstring": Self.substring, "all": .total, "calls": .total]
        guard let call = Self.allCases.first(where: { $0.rawValue.lowercased() == lowered }) ?? aliases[lowered] else { return nil }
        self = call
    }
}

struct HostCallBudget: Sendable, Equatable, CustomStringConvertible {
    enum Comparison: String, Sendable, CaseIterable {
        case atMost = "<=", atLeast = ">=", exactly = "==", less = "<", more = ">"
    }

    var comparison: Comparison
    var limit: Int

    func allows(_ count: Int) -> Bool {
        switch comparison {
        case .atMost: count <= limit
        case .atLeast: count >= limit
        case .exactly: count == limit
        case .less: count < limit
        case .more: count > limit
        }
    }

    var description: String { comparison.rawValue + String(limit) }
}

struct FieldMarkup: Sendable, Equatable {
    var text: String
    var caret: Int?
    var selection: Range<Int>?
    var marked: (text: String, at: Int)?

    static func == (a: FieldMarkup, b: FieldMarkup) -> Bool {
        a.text == b.text && a.caret == b.caret && a.selection == b.selection && a.marked?.text == b.marked?.text
            && a.marked?.at == b.marked?.at
    }

    init(parsing written: String) throws {
        var scanner = MarkupScanner()
        var escaped = false
        for character in written {
            if escaped {
                scanner.append(character == "n" ? "\n" : character == "t" ? "\t" : character)
                escaped = false
                continue
            }
            switch character {
            case "\\": escaped = true
            case "|": try scanner.caret()
            case "[": try scanner.open(.selection)
            case "]": try scanner.close(.selection)
            case "{": try scanner.open(.marked)
            case "}": try scanner.close(.marked)
            default: scanner.append(character)
            }
        }
        guard !escaped else { throw HostCaseError("a \\ at the end of the text") }
        self = try scanner.finish()
    }

    init(text: String, caret: Int? = nil, selection: Range<Int>? = nil, marked: (text: String, at: Int)? = nil) {
        (self.text, self.caret, self.selection, self.marked) = (text, caret, selection, marked)
    }
}

private struct MarkupScanner {
    enum Span { case selection, marked }

    var text = ""
    var markedText = ""
    var caretAt: Int?
    var open: (span: Span, at: Int)?
    var selection: Range<Int>?
    var marked: (text: String, at: Int)?
    var length: Int { (text as NSString).length }

    mutating func append(_ character: Character) {
        if open?.span == .marked { markedText.append(character) } else { text.append(character) }
    }

    mutating func caret() throws {
        guard caretAt == nil, open == nil else { throw HostCaseError("a second caret, or one inside [..] or {..}") }
        caretAt = length
    }

    mutating func open(_ span: Span) throws {
        let used = span == .selection ? selection != nil : marked != nil
        guard open == nil, !used else {
            throw HostCaseError("[..] and {..} once each, never one inside another")
        }
        open = (span, length)
    }

    mutating func close(_ span: Span) throws {
        guard let opened = open, opened.span == span else { throw HostCaseError("a \(span == .selection ? "]" : "}") with nothing open") }
        open = nil
        if span == .selection { selection = opened.at..<length } else { marked = (markedText, opened.at) }
    }

    func finish() throws -> FieldMarkup {
        guard open == nil else { throw HostCaseError("a [ or { not closed") }
        guard selection == nil || marked == nil else { throw HostCaseError("a selection and marked text at once") }
        guard caretAt == nil || (selection == nil && marked == nil) else {
            throw HostCaseError("a caret with a selection or marked text (they say where the caret is)")
        }
        return FieldMarkup(text: text, caret: caretAt, selection: selection, marked: marked)
    }
}

struct HostCaseError: Error, CustomStringConvertible, Equatable {
    var line: Int?
    var message: String

    init(_ message: String, line: Int? = nil) {
        (self.message, self.line) = (message, line)
    }

    var description: String { line.map { "line \($0): \(message)" } ?? message }
}
