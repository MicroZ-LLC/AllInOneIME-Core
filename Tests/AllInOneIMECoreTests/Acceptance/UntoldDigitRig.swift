import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

final class HeldMarkEngine: PinyinEngine {
    static let marks: [Character: String] = [".": "。", ",": "，", ":": "："]

    private let words = ["banben": "版本", "nihao": "你好"]
    private var letters = ""
    private var held: Character?
    private var pending: String?
    private var remembersDigit = false
    private var ascii = false

    private var rows: [String] {
        if let held { return [String(held), Self.marks[held] ?? ""] }
        return letters.isEmpty ? [] : [words[letters] ?? letters]
    }

    func forgetTypedDigit() { remembersDigit = false }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard mask & RimeKey.releaseMask == 0 else { return false }
        let taken = !ascii && mask & ~(RimeKey.shiftMask | RimeKey.lockMask) == 0 && take(keycode)
        if !taken, mask == 0 {
            if (0x20...0x7E).contains(keycode) { remembersDigit = (0x30...0x39).contains(keycode) }
            if keycode == RimeKey.returnKey || keycode == RimeKey.backSpace { remembersDigit = false }
        }
        return taken
    }

    private func take(_ keycode: Int32) -> Bool {
        let typed = (0x21...0x7E).contains(keycode) ? Character(Unicode.Scalar(UInt8(keycode))) : nil
        if let mark = held { return take(typed, keycode, whileHolding: mark) }
        if let typed, ("a"..."z").contains(typed) {
            letters.append(typed)
            return true
        }
        if let typed, let mark = Self.marks[typed] {
            if letters.isEmpty, remembersDigit {
                held = typed
            } else {
                put((rows.first ?? "") + mark)
            }
            return true
        }
        guard !letters.isEmpty else { return false }
        switch keycode {
        case RimeKey.space, 0x31...0x39: put(rows[0])
        case RimeKey.returnKey: put(letters)
        case RimeKey.backSpace: letters.removeLast()
        case RimeKey.escape: letters = ""
        default: break
        }
        return true
    }

    private func take(_ typed: Character?, _ keycode: Int32, whileHolding mark: Character) -> Bool {
        switch keycode {
        case 0x30...0x39:
            put(String(mark))
            return false
        case RimeKey.backSpace, RimeKey.escape: held = nil
        default:
            put(typed == mark ? Self.marks[mark] ?? "" : String(mark))
            if let typed, ("a"..."z").contains(typed) { letters = String(typed) }
        }
        return true
    }

    private func put(_ text: String) {
        pending = (pending ?? "") + text
        (letters, held, remembersDigit) = ("", nil, false)
    }

    func takeCommit() -> String? {
        defer { pending = nil }
        return pending
    }

    func snapshot() -> EngineSnapshot {
        EngineSnapshot(isComposing: !rows.isEmpty, preedit: rawInput, cursor: rawInput.count,
                       candidates: rows.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                       highlighted: 0, isAsciiMode: ascii)
    }

    func selectCandidate(onPage index: Int) -> Bool {
        guard rows.indices.contains(index) else { return false }
        put(rows[index])
        return true
    }

    func commitComposition() -> String? {
        guard let first = rows.first else { return nil }
        put(first)
        return takeCommit()
    }

    var rawInput: String { held.map { String($0) } ?? letters }
    func clearComposition() { (letters, held) = ("", nil) }
    func setAsciiMode(_ on: Bool) { ascii = on }
}

final class UntoldDigitRig {
    enum Field: Hashable, Sendable, CustomTestStringConvertible {
        case silent
        case emptyBox
        case textBeforeTheDigits
        case late(keys: Int)
        case telling

        static let withoutTheDigit: [Field] = [.emptyBox, .textBeforeTheDigits, .late(keys: 1), .late(keys: 2)]
        static let withoutText: [Field] = [.silent, .emptyBox]
        static let all: [Field] = [.silent] + withoutTheDigit + [.telling]

        var testDescription: String {
            switch self {
            case .silent: "a field that cannot be read"
            case .emptyBox: "a field that tells an empty box"
            case .textBeforeTheDigits: "a box that goes on telling the text from before the digits"
            case let .late(keys): "a page whose text comes \(keys) keys late"
            case .telling: "a field that tells everything"
            }
        }
    }

    final class World: @unchecked Sendable {
        let config: Config
        var button = false
        var wheel = false
        init(_ config: Config) { self.config = config }
    }

    let host: FakeHost
    let field: Field
    let readsOnlyWhatIsWanted: Bool
    private let world: World
    private var texts: [String]

    init(_ field: Field, there: String = "", readsOnlyWhatIsWanted: Bool = false) {
        var config = Config.default
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        config.autocomplete = false
        let world = World(config), engine = HeldMarkEngine()
        var services = SessionServices(loadSettings: { world.config })
        services.levelOne = { .engine(engine) }
        services.buttonUsedWithin = { _ in world.button }
        services.pointerUsedWithin = { _ in world.button || world.wheel }
        host = FakeHost(services: services)
        (self.world, self.field, self.readsOnlyWhatIsWanted, texts) = (world, field, readsOnlyWhatIsWanted, [there])
        host.tellsNoText = field == .silent
        host.appTypesKeys = true
        host.document = there
        host.focus()
    }

    var document: String { host.document }

    private var before: String { (host.document as NSString).substring(to: host.caret) }

    private var told: FieldContext {
        func telling(_ before: String) -> FieldContext {
            let end = before.utf16.count
            return FieldContext(read: .all, selectedRange: end..<end, beforeCaret: before.last.map { .text(String($0)) } ?? .nothing,
                                text: FieldText(before: before, after: ""))
        }
        switch field {
        case .silent: return FieldContext(read: [.secure], beforeCaret: .unknown)
        case .emptyBox: return telling("")
        case .textBeforeTheDigits: return telling(texts[0])
        case let .late(keys): return telling(texts[max(texts.count - 1 - keys, 0)])
        case .telling: return telling(before)
        }
    }

    private func wanted(for key: KeyEvent) -> FieldContext {
        let full = told
        var told = FieldContext()
        while true {
            let missing = host.session.fieldWants(for: key, given: told).subtracting(told.read)
            if missing.isEmpty { return told }
            told.read.formUnion(missing.intersection(full.read).union(missing.intersection(.secure)))
            if missing.contains(.selectedRange) { told.selectedRange = full.selectedRange }
            if missing.contains(.beforeCaret) { told.beforeCaret = full.beforeCaret }
            if missing.contains(.text) { told.text = full.text }
            if !missing.isSubset(of: told.read) { return told }
        }
    }

    @discardableResult
    func press(_ key: KeyEvent) -> Bool {
        let handled = host.press(key, with: readsOnlyWhatIsWanted ? wanted(for: key) : told)
        texts.append(before)
        (world.button, world.wheel) = (false, false)
        return handled
    }

    func type(_ text: String) {
        for character in text {
            switch character {
            case " ": press(FakeHost.space)
            case ":": press(KeyEvent(keyCode: 0x29, characters: ":", charactersIgnoringModifiers: ":", modifiers: .shift))
            default: press(KeyEvent(keyCode: 0, characters: String(character)))
            }
        }
    }

    func click(at caret: Int, theAppTells: Bool) {
        world.button = true
        if theAppTells { host.send(.pointerDown) }
        host.caretOffset = caret
        texts = [before]
    }

    func arrowLeft(to caret: Int) {
        press(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
        host.caretOffset = caret
        texts = [before]
    }

    func thePagePuts(_ text: String) {
        host.document += text
        texts.append(before)
    }

    func turnTheWheel() { world.wheel = true }
}
