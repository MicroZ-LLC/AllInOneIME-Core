import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TriggerPunctuationAcceptanceTests {
    typealias Suite = TriggerPunctuationAcceptanceTests

    static let punctuation: [String: String] = ["!": "！", "$": "¥", "^": "……"]
    static let punctuationTriggers = ["!", "$", "^"]
    static let otherTriggers = ["~", "#", "%", "&", "*", "+"]

    static let chineseCharacters: [String] = ["好", "你", "中", "们", "字"]
    static let chinesePunctuation: [String] = ["，", "。", "！", "？", "、", "；", "：", "）", "》", "」", "】"]
    static let wordCharacters: [String] = ["a", "z", "Q", "0", "7", ".", "_", "-"]

    static func key(_ symbol: String) -> KeyEvent {
        let codes: [String: UInt16] = ["~": 0x32, "!": 0x12, "@": 0x13, "#": 0x14, "$": 0x15, "%": 0x17, "^": 0x16,
                                       "&": 0x1A, "*": 0x1C, "+": 0x18]
        return KeyEvent(keyCode: codes[symbol] ?? 0, characters: symbol, charactersIgnoringModifiers: symbol,
                        modifiers: .shift)
    }

    final class RimeIcePunctuationEngine: PinyinEngine {
        static let marks: [Character: String] = [",": "，", ".": "。", "?": "？", "!": "！", "$": "¥", "^": "……"]
        var dictionary = ["hao": ["好", "号"], "nihao": ["你好", "拟好"], "xiexie": ["谢谢", "写写"]]
        private(set) var given: [Character?] = []
        private var input = ""
        private var ascii = false
        private var pending: String?

        private var words: [String] { input.isEmpty ? [] : dictionary[input] ?? [input] }

        func processKey(_ keycode: Int32, mask: Int32) -> Bool {
            if ascii || mask & RimeKey.releaseMask != 0 { return false }
            given.append((0x20...0x7E).contains(keycode) ? Character(Unicode.Scalar(UInt8(keycode))) : nil)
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
                if (0x20...0x7E).contains(keycode), let mark = Self.marks[Character(Unicode.Scalar(UInt8(keycode)))] {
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

    static func composer(trigger: String, before: Character?) -> (Composer, RimeIcePunctuationEngine) {
        let engine = RimeIcePunctuationEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.inputLanguages = [.chinese, .english]
        composer.setInputMode(.chinese)
        composer.commands = Command.builtins
        composer.commandTrigger = trigger
        composer.characterBeforeCaret = { before }
        return (composer, engine)
    }

    struct Outcome: CustomStringConvertible {
        let handled: Bool
        let typed: String
        let draft: String
        let listOpen: Bool

        init(_ response: Composer.Response, _ composer: Composer) {
            handled = response.handled
            typed = commits(response).joined()
            draft = composer.draft
            listOpen = !composer.draft.isEmpty && !composer.paletteMatches.isEmpty
        }

        var description: String {
            "handled \(handled), typed \(String(reflecting: typed)), draft \(String(reflecting: draft)), list \(listOpen)"
        }

        func opensTheList(_ trigger: String) -> Bool { handled && draft == trigger && listOpen && typed.isEmpty }

        func typesItsCharacter(_ trigger: String) -> Bool {
            guard draft.isEmpty, !listOpen else { return false }
            if let mark = TriggerPunctuationAcceptanceTests.punctuation[trigger] { return typed == mark }
            return !handled && typed.isEmpty
        }
    }

    static func press(_ symbol: String, trigger: String, before: Character?) -> Outcome {
        let (composer, _) = composer(trigger: trigger, before: before)
        return Outcome(composer.handleKeyDown(key(symbol)), composer)
    }

    @Test(arguments: punctuationTriggers, chineseCharacters)
    func afterAChineseCharacterTheMagicKeyIsThePunctuation(trigger: String, before: String) throws {
        let character = try #require(before.first)
        let outcome = Self.press(trigger, trigger: trigger, before: character)
        let mark = try #require(Self.punctuation[trigger])
        #expect(outcome.typed == mark && outcome.draft.isEmpty && !outcome.listOpen,
                "\(before)\(trigger): \(outcome); expected \(mark) and no list")
    }

    @Test(arguments: punctuationTriggers, chinesePunctuation)
    func afterChinesePunctuationTheMagicKeyIsThePunctuation(trigger: String, before: String) throws {
        let character = try #require(before.first)
        let outcome = Self.press(trigger, trigger: trigger, before: character)
        let mark = try #require(Self.punctuation[trigger])
        #expect(outcome.typed == mark && outcome.draft.isEmpty && !outcome.listOpen,
                "\(before)\(trigger): \(outcome); expected \(mark) and no list")
    }

    @Test(arguments: punctuationTriggers + ["@"])
    func afterANewlineTheListOpens(trigger: String) throws {
        let outcome = Self.press(trigger, trigger: trigger, before: "\n")
        #expect(outcome.opensTheList(trigger), "\"\\n\" then \(trigger): \(outcome)")
    }

    @Test(arguments: punctuationTriggers + ["@"], [" ", "\u{3000}"])
    func afterASpaceTheMagicKeyIsItsCharacter(trigger: String, before: String) throws {
        let character = try #require(before.first)
        let outcome = Self.press(trigger, trigger: trigger, before: character)
        #expect(outcome.typesItsCharacter(trigger), "\(String(reflecting: before)) then \(trigger): \(outcome)")
    }

    @Test(arguments: punctuationTriggers + ["@"])
    func atASentencesStartOrWhereUnknownTheListOpens(trigger: String) {
        let outcome = Self.press(trigger, trigger: trigger, before: nil)
        #expect(outcome.opensTheList(trigger), "\(trigger) with nothing before: \(outcome)")
    }

    @Test(arguments: punctuationTriggers + ["@"], wordCharacters)
    func afterAnASCIIWordCharacterTheMagicKeyIsItsCharacter(trigger: String, before: String) throws {
        let character = try #require(before.first)
        let outcome = Self.press(trigger, trigger: trigger, before: character)
        #expect(outcome.typesItsCharacter(trigger), "\(before)\(trigger): \(outcome); expected its own character, no list")
    }

    @Test(arguments: chineseCharacters + chinesePunctuation)
    func theDefaultAtAfterChineseIsText(before: String) throws {
        let character = try #require(before.first)
        let outcome = Self.press("@", trigger: "@", before: character)
        #expect(outcome.typesItsCharacter("@"), "\(before)@: \(outcome)")
    }

    @Test(arguments: otherTriggers, ["好", "，"])
    func magicKeysPinyinTypesAsThemselvesAreTextAfterChinese(trigger: String, before: String) throws {
        let character = try #require(before.first)
        let outcome = Self.press(trigger, trigger: trigger, before: character)
        #expect(outcome.typesItsCharacter(trigger), "\(before)\(trigger): \(outcome)")
    }

    @Test(arguments: punctuationTriggers)
    func notTheMagicKeyTheSymbolIsThePunctuationAfterChinese(symbol: String) throws {
        let outcome = Self.press(symbol, trigger: "@", before: "好")
        let mark = try #require(Self.punctuation[symbol])
        #expect(outcome.typed == mark && outcome.draft.isEmpty && !outcome.listOpen, "好\(symbol) with @: \(outcome)")
    }

    @Test(arguments: punctuationTriggers)
    func whilePinyinIsComposedTheMagicKeyIsThePunctuation(trigger: String) throws {
        for before in [nil, Character("好"), Character(" ")] {
            let (composer, _) = Self.composer(trigger: trigger, before: before)
            for letter in "nihao" { _ = composer.handleKeyDown(k(String(letter))) }
            #expect(composer.isComposing, "nihao isn't composed")
            let outcome = Outcome(composer.handleKeyDown(Self.key(trigger)), composer)
            let mark = try #require(Self.punctuation[trigger])
            #expect(outcome.typed == "你好" + mark && outcome.draft.isEmpty && !outcome.listOpen && !composer.isComposing,
                    "nihao\(trigger) (before: \(String(describing: before))): \(outcome)")
        }
    }

    @Test func theMagicKeysThatArePunctuationAreExactlyThoseRimeIceTypesAsChinese() {
        #expect(Config.punctuationTriggers == Set(Self.punctuationTriggers.compactMap(\.first)),
                "\(Config.punctuationTriggers.sorted())")
        for symbol in Self.punctuationTriggers + Self.otherTriggers + ["@"] {
            #expect(Config.commandTriggers.contains(symbol), "\(symbol) can't be the magic key")
        }
    }

    final class World: @unchecked Sendable {
        var config: Config
        init(_ config: Config) { self.config = config }
    }

    enum Field: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readable
        case macReads
        case unreadable
        case terminal
        var testDescription: String { rawValue }

        static let telling: [Field] = [.readable, .macReads]
        static let silent: [Field] = [.unreadable, .terminal]
    }

    struct Rig {
        let host: FakeHost
        let engine: RimeIcePunctuationEngine
        let field: Field
        let trigger: String

        init(_ field: Field, trigger: String, document: String = "") {
            var config = Config.default
            config.inputLanguages = [.chinese, .english]
            config.defaultInput = .chinese
            config.autocomplete = false
            config.commandTrigger = trigger
            let world = World(config)
            var services = SessionServices(loadSettings: { world.config })
            let engine = RimeIcePunctuationEngine()
            services.levelOne = { .engine(engine) }
            let host = FakeHost(services: services)
            host.app = "com.example.editor"
            host.terminal = field == .terminal
            host.tellsNoText = field == .unreadable || field == .terminal
            host.readsWhatIsWanted = field == .macReads
            host.appTypesKeys = true
            host.document = document
            host.focus()
            (self.host, self.engine, self.field, self.trigger) = (host, engine, field, trigger)
        }

        var document: String { host.document }
        var listOpen: Bool { host.composer.draft == trigger && !(host.panel?.rows ?? []).isEmpty }
        var idle: Bool { host.composer.draft.isEmpty && !host.composer.isComposing && (host.panel?.rows ?? []).isEmpty }
        var state: String {
            "document \(String(reflecting: document)), draft \(String(reflecting: host.composer.draft)), "
                + "rows \((host.panel?.rows ?? []).map(\.text))"
        }

        @discardableResult
        func press(_ key: KeyEvent) -> Bool {
            switch field {
            case .readable: return host.press(key, with: host.context)
            case .macReads: return host.press(key)
            case .unreadable, .terminal:
                return host.press(key, with: FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil))
            }
        }

        func type(_ text: String) {
            for character in text {
                let symbol = String(character)
                if character == " " {
                    press(FakeHost.space)
                } else if Suite.punctuationTriggers.contains(symbol) || Suite.otherTriggers.contains(symbol) || symbol == "@" {
                    press(Suite.key(symbol))
                } else {
                    press(KeyEvent(keyCode: 0, characters: symbol))
                }
            }
        }

        func pinyin(_ letters: String) {
            type(letters)
            press(FakeHost.space)
        }
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func sessionAfterChineseTypedTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        #expect(rig.document == "你好")
        rig.press(Self.key(trigger))
        let mark = try #require(Self.punctuation[trigger])
        #expect(rig.document == "你好" + mark && rig.idle, "\(field) 你好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func sessionAfterChineseAlreadyThereTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger, document: "你好")
        rig.press(Self.key(trigger))
        let mark = try #require(Self.punctuation[trigger])
        #expect(rig.document == "你好" + mark && rig.idle, "\(field) 你好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func sessionAfterChinesePunctuationTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("hao")
        rig.type(",")
        #expect(rig.document == "好，")
        rig.press(Self.key(trigger))
        let mark = try #require(Self.punctuation[trigger])
        #expect(rig.document == "好，" + mark && rig.idle, "\(field) 好，\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func sessionTheMagicKeyTwiceAfterChineseIsThePunctuationTwice(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.press(Self.key(trigger))
        rig.press(Self.key(trigger))
        let mark = try #require(Self.punctuation[trigger])
        #expect(rig.document == "你好" + mark + mark && rig.idle, "\(field) 你好\(trigger)\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.allCases, punctuationTriggers + ["@"])
    func sessionInAnEmptyFieldTheListOpens(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger)
        rig.press(Self.key(trigger))
        #expect(rig.listOpen && rig.document.isEmpty, "\(field) \(trigger): \(rig.state)")
    }

    @Test(arguments: Field.allCases, punctuationTriggers + ["@"])
    func sessionAfterASpaceTheMagicKeyIsItsCharacter(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.type(" ")
        #expect(rig.document == "你好 ")
        rig.press(Self.key(trigger))
        let typed = Self.punctuation[trigger] ?? trigger
        #expect(rig.document == "你好 " + typed && rig.idle, "\(field) 你好 \(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers + ["@"])
    func sessionAfterASpaceAlreadyThereTheMagicKeyIsItsCharacter(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger, document: "你好 ")
        rig.press(Self.key(trigger))
        let typed = Self.punctuation[trigger] ?? trigger
        #expect(rig.document == "你好 " + typed && rig.idle, "\(field) 你好 \(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers + ["@"])
    func sessionAfterANewlineTheListOpens(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger, document: "你好\n")
        rig.press(Self.key(trigger))
        #expect(rig.listOpen && rig.document == "你好\n", "\(field) 你好⏎\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.allCases, punctuationTriggers + ["@"])
    func sessionAfterADigitTypedTheMagicKeyIsItsCharacter(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger)
        rig.type("3")
        rig.press(Self.key(trigger))
        let typed = Self.punctuation[trigger] ?? trigger
        #expect(rig.document == "3" + typed && rig.idle, "\(field) 3\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func sessionAfterAnASCIIWordAlreadyThereTheMagicKeyIsItsCharacter(field: Field, trigger: String) throws {
        let mark = try #require(Self.punctuation[trigger])
        for word in ["abc", "v2", "a.b", "x_", "x-"] {
            let rig = Rig(field, trigger: trigger, document: word)
            rig.press(Self.key(trigger))
            #expect(rig.document == word + mark && rig.idle, "\(field) \(word)\(trigger): \(rig.state)")
        }
    }

    @Test(arguments: Field.silent, punctuationTriggers + ["@"])
    func sessionWhereTheFieldTellsNothingTheListOpens(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger, document: "你好")
        rig.press(Self.key(trigger))
        #expect(rig.listOpen && rig.document == "你好", "\(field) 你好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling)
    func sessionTheDefaultAtAfterChineseIsText(field: Field) {
        let typed = Rig(field, trigger: "@")
        typed.pinyin("xiexie")
        typed.press(Self.key("@"))
        #expect(typed.idle && typed.document == "谢谢@", "\(field) 谢谢@: \(typed.state)")

        let punctuated = Rig(field, trigger: "@")
        punctuated.pinyin("hao")
        punctuated.type(",")
        punctuated.press(Self.key("@"))
        #expect(punctuated.idle && punctuated.document == "好，@", "\(field) 好，@: \(punctuated.state)")

        let already = Rig(field, trigger: "@", document: "谢谢")
        already.press(Self.key("@"))
        #expect(already.idle && already.document == "谢谢@", "\(field) 谢谢@ (already there): \(already.state)")
    }

    @Test(arguments: Field.telling, otherTriggers)
    func sessionMagicKeysPinyinTypesAsThemselvesAreTextAfterChinese(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.press(Self.key(trigger))
        #expect(rig.idle && rig.document == "你好" + trigger, "\(field) 你好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.allCases, punctuationTriggers)
    func sessionWhilePinyinIsComposedTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.type("nihao")
        #expect(rig.host.composer.isComposing)
        rig.press(Self.key(trigger))
        let mark = try #require(Self.punctuation[trigger])
        #expect(rig.document == "你好" + mark && rig.idle, "\(field) nihao\(trigger): \(rig.state)")
    }
}
