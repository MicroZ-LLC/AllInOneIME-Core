import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct DigitPunctuationAcceptanceTests {
    typealias Suite = DigitPunctuationAcceptanceTests

    final class PunctuationEngine: PinyinEngine {
        static let punctuation: [Character: String] = [".": "。", ",": "，", ":": "：", "?": "？", "!": "！", ";": "；"]
        var dictionary = ["hao": ["好", "号"], "nihao": ["你好", "拟好"], "jintian": ["今天", "金天"]]
        private var input = ""
        private var ascii = false
        private var pending: String?

        private var words: [String] { input.isEmpty ? [] : dictionary[input] ?? [input] }

        func processKey(_ keycode: Int32, mask: Int32) -> Bool {
            if ascii || mask & RimeKey.releaseMask != 0 { return false }
            let composing = !input.isEmpty
            switch keycode {
            case 0x61...0x7A:
                input.append(Character(Unicode.Scalar(UInt8(keycode))))
                return true
            case RimeKey.space where composing:
                emit(words[0])
                input = ""
                return true
            case 0x31...0x39 where composing:
                let index = Int(keycode - 0x31)
                if words.indices.contains(index) {
                    emit(words[index])
                    input = ""
                }
                return true
            case RimeKey.returnKey where composing:
                emit(input)
                input = ""
                return true
            case RimeKey.backSpace where composing:
                input.removeLast()
                return true
            case RimeKey.escape where composing:
                input = ""
                return true
            default:
                if (0x20...0x7E).contains(keycode),
                   let mark = Self.punctuation[Character(Unicode.Scalar(UInt8(keycode)))] {
                    if composing { emit(words[0]) }
                    input = ""
                    emit(mark)
                    return true
                }
                return composing
            }
        }

        private func emit(_ text: String) { pending = (pending ?? "") + text }

        func takeCommit() -> String? {
            defer { pending = nil }
            return pending
        }

        func snapshot() -> EngineSnapshot {
            EngineSnapshot(isComposing: !input.isEmpty, preedit: input, cursor: input.count,
                           candidates: words.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                           highlighted: 0, isAsciiMode: ascii)
        }

        func selectCandidate(onPage index: Int) -> Bool {
            guard words.indices.contains(index) else { return false }
            emit(words[index])
            input = ""
            return true
        }

        func deleteCandidate(onPage index: Int) -> Bool { false }
        func setRemovedCandidates(_ texts: [String]) {}

        func commitComposition() -> String? {
            guard !input.isEmpty else { return nil }
            emit(words[0])
            input = ""
            return takeCommit()
        }

        var rawInput: String { input }
        func clearComposition() { input = "" }
        func setAsciiMode(_ on: Bool) { ascii = on }
        var language: Language { .chinese }
        func selectSchema(_ id: String) -> Bool { true }
    }

    final class World: @unchecked Sendable {
        var config: Config
        var clicked = false
        init(_ config: Config) { self.config = config }
    }

    enum Field: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readable
        case unreadable
        case terminal
        var testDescription: String { rawValue }
        var readable: Bool { self == .readable }
    }

    struct Rig {
        let host: FakeHost
        let world: World
        let field: Field

        init(_ field: Field, start: Language = .chinese, document: String = "") {
            var config = Config.default
            config.inputLanguages = [.chinese, .english]
            config.defaultInput = start
            config.changeProfile(for: "com.tencent.xinWeChat") { $0.inputLanguage = start }
            config.autocomplete = false
            let world = World(config)
            var services = SessionServices(loadSettings: { world.config })
            let engine = PunctuationEngine()
            services.levelOne = { .engine(engine) }
            services.buttonUsedWithin = { _ in world.clicked }
            services.pointerUsedWithin = { _ in world.clicked }
            let host = FakeHost(services: services)
            host.app = field == .unreadable ? "com.tencent.xinWeChat" : "com.example.editor"
            host.terminal = field == .terminal
            host.tellsNoText = !field.readable
            host.appTypesKeys = true
            host.document = document
            host.focus()
            (self.host, self.world, self.field) = (host, world, field)
        }

        var context: FieldContext {
            if field.readable { return host.context }
            return FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil)
        }

        var document: String { host.document }

        @discardableResult
        func press(_ key: KeyEvent) -> Bool { host.press(key, with: context) }

        func type(_ text: String) {
            for character in text {
                press(character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character)))
            }
        }

        func pinyin(_ letters: String) {
            type(letters)
            press(FakeHost.space)
        }
    }

    static func key(_ code: UInt16, _ characters: String, ignoring: String? = nil, _ modifiers: KeyModifiers = []) -> KeyEvent {
        KeyEvent(keyCode: code, characters: characters, charactersIgnoringModifiers: ignoring ?? characters, modifiers: modifiers)
    }

    static let numbers = ["3.14", "10:30", "1,000", "0.5", "2,3", "12:00:59", "1,234.56"]

    @Test(arguments: Field.allCases, numbers)
    func numbersComeOutAsTyped(field: Field, number: String) {
        let rig = Rig(field)
        rig.type(number)
        #expect(rig.document == number)
        #expect(rig.host.marked.isEmpty)
    }

    @Test(arguments: Field.allCases)
    func numberAfterChinese(field: Field) {
        let rig = Rig(field)
        rig.pinyin("jintian")
        rig.type("10:30")
        #expect(rig.document == "今天10:30")
        rig.pinyin("hao")
        rig.type("3.14")
        #expect(rig.document == "今天10:30好3.14")
    }

    @Test(arguments: Field.allCases, ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"])
    func everyDigitKeepsEachMarkASCII(field: Field, digit: String) {
        for mark in [".", ",", ":"] {
            let rig = Rig(field)
            rig.type(digit + mark)
            #expect(rig.document == digit + mark, "\(digit)\(mark)")
        }
    }

    @Test(arguments: [".", ",", ":"])
    func readableDigitAlreadyThere(mark: String) {
        let rig = Rig(.readable, document: "价格 42")
        rig.type(mark)
        #expect(rig.document == "价格 42" + mark)
    }

    @Test func readableDigitAfterClick() {
        let rig = Rig(.readable)
        rig.type("3")
        rig.world.clicked = true
        rig.host.send(.commit)
        rig.type(".")
        #expect(rig.document == "3.")
    }

    @Test func readableNonDigitBeatsMemory() {
        let rig = Rig(.readable)
        rig.type("3")
        rig.host.document = "3元"
        rig.type(".")
        #expect(rig.document == "3元。")
    }

    @Test func readableEmptyField() {
        let rig = Rig(.readable)
        rig.type(".")
        #expect(rig.document == "。")
    }

    enum Clearing: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case click
        case left, right, up, down
        case commandLeft, commandRight, commandUp, commandDown
        case focusChange
        case newFieldFocus
        case shiftLeftSelection
        case selectAll
        case commandVPaste
        case spaceTyped
        case letterViaPinyin
        case chinesePunctuation
        case asciiPunctuation
        case digitPicksCandidate
        var testDescription: String { rawValue }

        func apply(_ rig: Rig) {
            switch self {
            case .click:
                rig.world.clicked = true
                rig.host.send(.commit)
            case .left: rig.press(Suite.key(VirtualKey.left, "\u{F702}"))
            case .right: rig.press(Suite.key(VirtualKey.right, "\u{F703}"))
            case .up: rig.press(Suite.key(VirtualKey.up, "\u{F700}"))
            case .down: rig.press(Suite.key(VirtualKey.down, "\u{F701}"))
            case .commandLeft: rig.press(Suite.key(VirtualKey.left, "\u{F702}", .command))
            case .commandRight: rig.press(Suite.key(VirtualKey.right, "\u{F703}", .command))
            case .commandUp: rig.press(Suite.key(VirtualKey.up, "\u{F700}", .command))
            case .commandDown: rig.press(Suite.key(VirtualKey.down, "\u{F701}", .command))
            case .focusChange:
                rig.host.send(.blur)
                rig.host.focus()
            case .newFieldFocus:
                rig.host.send(.focus(FieldInfo(app: "com.example.other", terminal: rig.field == .terminal)))
            case .shiftLeftSelection: rig.press(Suite.key(VirtualKey.left, "\u{F702}", .shift))
            case .selectAll: rig.press(Suite.key(0x00, "a", .command))
            case .commandVPaste:
                rig.host.clipboard = .text("abc")
                if !rig.press(Suite.key(0x09, "v", .command)) { rig.host.document += "abc" }
            case .spaceTyped: rig.press(FakeHost.space)
            case .letterViaPinyin: rig.pinyin("hao")
            case .chinesePunctuation: rig.type("?")
            case .asciiPunctuation: rig.type(".")
            case .digitPicksCandidate:
                rig.type("hao")
                rig.type("1")
            }
        }
    }

    @Test(arguments: [Field.unreadable, .terminal])
    func unreadableRemembersDigit(field: Field) {
        let rig = Rig(field)
        rig.type("3")
        rig.type(".")
        #expect(rig.document == "3.")
    }

    @Test(arguments: [Field.unreadable, .terminal], Clearing.allCases)
    func unreadableMemoryCleared(field: Field, clearing: Clearing) {
        let rig = Rig(field)
        rig.type("3")
        clearing.apply(rig)
        rig.world.clicked = false
        let before = rig.document
        rig.type(".")
        #expect(rig.document == before + "。", "\(clearing): \(before) then .")
        #expect(rig.host.marked.isEmpty)
    }

    @Test func unreadableToldSelection() {
        let rig = Rig(.unreadable)
        rig.type("3")
        rig.host.selection = 0..<1
        let told = FieldContext(read: [.secure, .selectedRange, .selection], secure: false,
                                selectedRange: 0..<1, selection: Composer.Selection(text: "3", range: 0..<1),
                                beforeCaret: .unknown, text: nil)
        rig.host.press(KeyEvent(keyCode: 0, characters: "."), with: told)
        #expect(rig.document == "。")
    }

    @Test(arguments: [Field.unreadable, .terminal])
    func unreadableDigitAfterClearing(field: Field) {
        let rig = Rig(field)
        rig.type("3")
        rig.press(Suite.key(VirtualKey.left, "\u{F702}"))
        rig.type("5.")
        #expect(rig.document == "35.")
    }

    @Test(arguments: Field.allCases, [("?", "？"), ("!", "！"), (";", "；")])
    func otherPunctuationAfterDigit(field: Field, mark: (String, String)) {
        let rig = Rig(field)
        rig.type("3" + mark.0)
        #expect(rig.document == "3" + mark.1)
    }

    @Test(arguments: Field.allCases, [(".", "。"), (",", "，"), (":", "：")])
    func punctuationAfterChinese(field: Field, mark: (String, String)) {
        let rig = Rig(field)
        rig.pinyin("hao")
        rig.type(mark.0)
        #expect(rig.document == "好" + mark.1)
    }

    @Test func punctuationAfterChineseAlreadyThere() {
        let rig = Rig(.readable, document: "好")
        rig.type(".")
        #expect(rig.document == "好。")
    }

    @Test(arguments: Field.allCases, ["3.14", "10:30", "1,000", "ok.", "3?"])
    func englishMode(field: Field, text: String) {
        let rig = Rig(field, start: .english)
        rig.type(text)
        #expect(rig.document == text)
    }

    @Test(arguments: Field.allCases)
    func fullWidthDigits(field: Field) {
        let readable = Rig(.readable, document: "１２３")
        readable.type(".")
        #expect(readable.document == "１２３。")

        let rig = Rig(field)
        rig.type("３")
        rig.type(".")
        #expect(rig.document == "３。")
    }

    @Test(arguments: Field.allCases)
    func digitPickingCandidate(field: Field) {
        let rig = Rig(field)
        rig.type("hao2")
        rig.type(".")
        #expect(rig.document == "号。")
    }

    @Test(arguments: Field.allCases)
    func punctuationWhileComposing(field: Field) {
        let rig = Rig(field)
        rig.type("3")
        rig.type("hao.")
        #expect(rig.document == "3好。")
    }
}
