import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class DigitMemoryEngine: PinyinEngine {
    static let marks: [Character: String] = [".": "。", ",": "，", ":": "：", "?": "？", "!": "！"]
    static let separators: Set<Character> = [".", ",", ":"]

    var dictionary = ["hao": ["好", "号"], "nihao": ["你好", "拟好"], "jintian": ["今天", "金天"]]
    private(set) var remembersDigit = false
    private(set) var askedWhileComposing: [Bool] = []
    private var letters = ""
    private var held: Character?
    private var ascii = false
    private var pending: String?

    var isComposing: Bool { held != nil || !letters.isEmpty }

    private var rows: [String] {
        if let held { return [String(held), Self.marks[held] ?? ""] }
        return letters.isEmpty ? [] : dictionary[letters] ?? [letters]
    }

    func forgetTypedDigit() {
        askedWhileComposing.append(isComposing)
        remembersDigit = false
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard mask & RimeKey.releaseMask == 0 else { return false }
        let taken = !ascii && take(keycode, mask: mask)
        if !taken, mask == 0 { follow(keycode) }
        return taken
    }

    private func follow(_ keycode: Int32) {
        switch keycode {
        case RimeKey.returnKey, RimeKey.backSpace: remembersDigit = false
        case 0x20...0x7E: remembersDigit = (0x30...0x39).contains(keycode)
        default: break
        }
    }

    private func take(_ keycode: Int32, mask: Int32) -> Bool {
        guard mask & ~(RimeKey.shiftMask | RimeKey.lockMask) == 0 else { return isComposing }
        let typed = (0x21...0x7E).contains(keycode) ? Character(Unicode.Scalar(UInt8(keycode))) : nil
        if let mark = held { return takeWhileHolding(mark, keycode, typed) }
        if let typed, ("a"..."z").contains(typed) {
            letters.append(typed)
            return true
        }
        if !letters.isEmpty, takeWhileSpelling(keycode, typed) { return true }
        guard let typed, let mark = Self.marks[typed] else { return isComposing }
        if remembersDigit, Self.separators.contains(typed) { held = typed } else { emit(mark) }
        return true
    }

    private func takeWhileHolding(_ mark: Character, _ keycode: Int32, _ typed: Character?) -> Bool {
        switch keycode {
        case RimeKey.backSpace, RimeKey.escape:
            held = nil
            return true
        case RimeKey.space, RimeKey.returnKey, 0x30...0x39:
            held = nil
            emit(String(mark))
            return !(0x30...0x39).contains(keycode)
        default:
            guard let typed, ("a"..."z").contains(typed) || Self.marks[typed] != nil else { return true }
            held = nil
            emit(typed == mark ? Self.marks[mark] ?? "" : String(mark) + (Self.marks[typed] ?? ""))
            if Self.marks[typed] == nil { letters = String(typed) }
            return true
        }
    }

    private func takeWhileSpelling(_ keycode: Int32, _ typed: Character?) -> Bool {
        switch keycode {
        case RimeKey.space: return select(0)
        case 0x31...0x39:
            _ = select(Int(keycode - 0x31))
            return true
        case RimeKey.returnKey:
            emit(letters)
            letters = ""
        case RimeKey.backSpace: letters.removeLast()
        case RimeKey.escape: letters = ""
        default:
            guard let typed, let mark = Self.marks[typed] else { return false }
            _ = select(0)
            emit(mark)
        }
        return true
    }

    private func select(_ index: Int) -> Bool {
        guard rows.indices.contains(index) else { return false }
        emit(rows[index])
        clearComposition()
        return true
    }

    private func emit(_ text: String) {
        pending = (pending ?? "") + text
        remembersDigit = false
    }

    func takeCommit() -> String? {
        defer { pending = nil }
        return pending
    }

    func snapshot() -> EngineSnapshot {
        EngineSnapshot(isComposing: isComposing, preedit: rawInput, cursor: rawInput.count,
                       candidates: rows.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                       highlighted: 0, isAsciiMode: ascii)
    }

    func selectCandidate(onPage index: Int) -> Bool { select(index) }

    func commitComposition() -> String? {
        guard select(0) else { return nil }
        return takeCommit()
    }

    var rawInput: String { held.map { String($0) } ?? letters }
    func clearComposition() { (held, letters) = (nil, "") }
    func setAsciiMode(_ on: Bool) { ascii = on }
    var language: Language { .chinese }
    func selectSchema(_ id: String) -> Bool { true }
}

final class DigitMemoryRig {
    enum Field: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readable = "a readable field"
        case readWhereWanted = "a field read only where a key asks"
        case unreadable = "a field that can't be read"
        case terminal = "a terminal"

        static let told: [Field] = [.readable, .readWhereWanted]
        var testDescription: String { rawValue }
    }

    enum Way: Sendable {
        case mouse
        case appEndsInput
        case key(KeyEvent, times: Int)
        case anotherField
    }

    struct Move: Sendable, CustomTestStringConvertible {
        var name: String
        var start: String
        var digits: String
        var end: String
        var way: Way
        var testDescription: String { name }

        init(_ name: String, _ start: String, _ digits: String, _ end: String, _ way: Way) {
            (self.name, self.start, self.digits, self.end, self.way) = (name, start, digits, end, way)
        }

        func after(_ typed: String) -> String { end.replacingOccurrences(of: "|", with: typed + "|") }
    }

    static func arrow(_ code: UInt16, _ modifiers: KeyModifiers = []) -> KeyEvent {
        let characters = [VirtualKey.up: "\u{F700}", VirtualKey.down: "\u{F701}", VirtualKey.left: "\u{F702}", VirtualKey.right: "\u{F703}",
                          VirtualKey.home: "\u{F729}", VirtualKey.end: "\u{F72B}"]
        return KeyEvent(keyCode: code, characters: characters[code] ?? "", modifiers: modifiers)
    }

    static let moves: [Move] = [
        Move("a click", "你好\n|", "5", "你好|\n5", .mouse),
        Move("a click only the app tells", "你好\n|", "5", "你好|\n5", .appEndsInput),
        Move("←", "你好|", "5", "你好|5", .key(arrow(VirtualKey.left), times: 1)),
        Move("→", "|你好", "5", "5你好|", .key(arrow(VirtualKey.right), times: 2)),
        Move("↑", "你好\n|", "55", "你好|\n55", .key(arrow(VirtualKey.up), times: 1)),
        Move("↓", "|\n你好", "55", "55\n你好|", .key(arrow(VirtualKey.down), times: 1)),
        Move("⌘← to where the line wraps", "今天你好|", "5", "今天|你好5", .key(arrow(VirtualKey.left, .command), times: 1)),
        Move("⌘→", "|你好", "5", "5你好|", .key(arrow(VirtualKey.right, .command), times: 1)),
        Move("⌘↑ to an empty start", "你好|", "5", "|你好5", .key(arrow(VirtualKey.up, .command), times: 1)),
        Move("⌘↓", "|\n你好", "5", "5\n你好|", .key(arrow(VirtualKey.down, .command), times: 1)),
        Move("⌥←", "你好|", "5", "你好|5", .key(arrow(VirtualKey.left, .option), times: 1)),
        Move("End", "|你好", "5", "5你好|", .key(arrow(VirtualKey.end), times: 1)),
        Move("another field", "价格|", "5", "你好|", .anotherField),
    ]

    static let marks = [(typed: ".", chinese: "。"), (typed: ",", chinese: "，"), (typed: ":", chinese: "：")]
    static let chat = "com.tencent.xinWeChat"

    final class World: @unchecked Sendable {
        let config: Config
        var clicked = false
        init(_ config: Config) { self.config = config }
    }

    let host: FakeHost
    let engine: DigitMemoryEngine
    let field: Field
    private let world: World
    private(set) var askedAt: [String] = []

    init(_ field: Field, _ start: String = "|") {
        var config = Config.default
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        config.changeProfile(for: Self.chat) { $0.inputLanguage = .chinese }
        config.autocomplete = false
        config.commandTrigger = "@"
        let world = World(config), engine = DigitMemoryEngine()
        var services = SessionServices(loadSettings: { world.config })
        services.levelOne = { .engine(engine) }
        services.buttonUsedWithin = { _ in world.clicked }
        services.pointerUsedWithin = { _ in world.clicked }
        host = FakeHost(services: services)
        (self.world, self.engine, self.field) = (world, engine, field)
        host.app = field == .unreadable ? Self.chat : "com.example.editor"
        host.terminal = field == .terminal
        host.tellsNoText = !Field.told.contains(field)
        host.appTypesKeys = true
        show(start)
        host.focus()
    }

    private func show(_ text: String) {
        let parts = text.components(separatedBy: "|")
        host.document = parts.joined()
        host.caretOffset = parts[0].utf16.count
    }

    var shown: String {
        let text = host.document as NSString
        return text.substring(to: host.caret) + "|" + text.substring(from: host.caret)
    }

    private func context(for key: KeyEvent) -> FieldContext {
        switch field {
        case .readable: host.context
        case .readWhereWanted: host.context(wantedFor: key)
        case .unreadable, .terminal: FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil)
        }
    }

    static func key(_ character: Character) -> KeyEvent {
        switch character {
        case " ": FakeHost.space
        case "@": FakeHost.at
        case "\n": FakeHost.enter
        case ":": KeyEvent(keyCode: 0x29, characters: ":", charactersIgnoringModifiers: ":", modifiers: .shift)
        default: KeyEvent(keyCode: 0, characters: String(character))
        }
    }

    @discardableResult
    func press(_ key: KeyEvent) -> Bool {
        let asked = engine.askedWhileComposing.count
        let handled = host.press(key, with: context(for: key))
        askedAt += Array(repeating: key.characters, count: engine.askedWhileComposing.count - asked)
        let text = host.document as NSString, caret = host.caret
        if !handled, key.key == .enter {
            show(text.substring(to: caret) + "\n|" + text.substring(from: caret))
        } else if !handled, key.key == .backspace, caret > 0 {
            show(text.substring(to: caret - 1) + "|" + text.substring(from: caret))
        }
        return handled
    }

    func type(_ text: String) { for character in text { press(Self.key(character)) } }

    func move(_ move: Move) {
        world.clicked = true
        switch move.way {
        case .mouse:
            host.send(.pointerDown)
            show(move.end)
        case .appEndsInput:
            show(move.end)
            host.send(.commit)
        case let .key(key, times):
            world.clicked = false
            for _ in 0..<times { press(key) }
            show(move.end)
        case .anotherField:
            host.send(.blur)
            show(move.end)
            host.focus()
        }
        world.clicked = false
    }

    func expectPutIn(_ text: String, _ step: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(shown == text, "\(step)", sourceLocation: sourceLocation)
        #expect(!engine.isComposing && !host.composer.engineState.isComposing, "\(step): \(engine.rawInput) is left composing",
                sourceLocation: sourceLocation)
        #expect(host.panel == nil, "\(step): a panel with \(host.panel?.rows.map(\.text) ?? [])", sourceLocation: sourceLocation)
    }
}
