import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TriggerPunctuationAfterOwnCommitAcceptanceTests {
    typealias Base = TriggerPunctuationAcceptanceTests

    static let punctuationTriggers = Base.punctuationTriggers
    static func mark(_ trigger: String) throws -> String { try #require(Base.punctuation[trigger]) }

    final class World: @unchecked Sendable {
        var config: Config
        var clicked = false
        var fnHeld = false
        var now: TimeInterval = 100
        init(_ config: Config) { self.config = config }
    }

    enum Field: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case terminal
        case terminalMacReads
        case unreadable
        case caretOnly
        case readable
        case macReads
        var testDescription: String { rawValue }

        static let silent: [Field] = [.terminal, .terminalMacReads, .unreadable, .caretOnly]
        static let telling: [Field] = [.readable, .macReads]
        var isTerminal: Bool { self == .terminal || self == .terminalMacReads }
    }

    struct Rig {
        let host: FakeHost
        let world: World
        let field: Field
        let trigger: String

        init(_ field: Field, trigger: String, document: String = "", voice: Bool = false) {
            var config = Config.default
            config.inputLanguages = [.chinese, .english]
            config.defaultInput = .chinese
            config.autocomplete = false
            config.commandTrigger = trigger
            if voice { config.voiceInput = true }
            let world = World(config)
            var services = SessionServices(loadSettings: { world.config })
            let engine = Base.RimeIcePunctuationEngine()
            services.levelOne = { .engine(engine) }
            services.buttonUsedWithin = { _ in world.clicked }
            services.pointerUsedWithin = { _ in world.clicked }
            if voice {
                services.voiceSupported = { true }
                services.fnKeyAction = { .nothing }
                services.isVoiceKeyHeld = { world.fnHeld }
                services.uptime = { world.now }
            }
            let host = FakeHost(services: services)
            host.app = "com.example.editor"
            host.terminal = field.isTerminal
            host.tellsNoText = Field.silent.contains(field)
            host.readsWhatIsWanted = field == .macReads || field == .terminalMacReads
            host.appTypesKeys = true
            host.document = document
            host.focus()
            (self.host, self.world, self.field, self.trigger) = (host, world, field, trigger)
        }

        var document: String { host.document }
        var listOpen: Bool { host.composer.draft == trigger && !(host.panel?.rows ?? []).isEmpty }
        var idle: Bool { host.composer.draft.isEmpty && !host.composer.isComposing && (host.panel?.rows ?? []).isEmpty }
        var state: String {
            "document \(String(reflecting: document)), draft \(String(reflecting: host.composer.draft)), "
                + "rows \((host.panel?.rows ?? []).map(\.text))"
        }

        var told: FieldContext {
            switch field {
            case .readable, .macReads: return host.context
            case .terminal, .terminalMacReads, .unreadable:
                return FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil)
            case .caretOnly:
                return FieldContext(read: [.secure, .selectedRange, .beforeCaret], secure: false,
                                    selectedRange: host.caret..<host.caret, beforeCaret: .unknown, text: nil)
            }
        }

        @discardableResult
        func press(_ key: KeyEvent) -> Bool {
            switch field {
            case .macReads, .terminalMacReads: return host.press(key)
            default: return host.press(key, with: told)
            }
        }

        func type(_ text: String) {
            for character in text {
                let symbol = String(character)
                if character == " " {
                    press(FakeHost.space)
                } else if Base.punctuationTriggers.contains(symbol) || Base.otherTriggers.contains(symbol) || symbol == "@" {
                    press(Base.key(symbol))
                } else {
                    press(KeyEvent(keyCode: 0, characters: symbol))
                }
            }
        }

        func pinyin(_ letters: String, pick: KeyEvent = FakeHost.space) {
            type(letters)
            press(pick)
        }

        func magicKey() { press(Base.key(trigger)) }

        func speak(_ words: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
            world.fnHeld = true
            host.send(.modifiers(ModifierChange(key: .function, modifiers: [.function], timestamp: world.now), told))
            world.now += 1
            host.fireTimers { (host.timerDelays[$0] ?? 0) <= 1 }
            let started = host.platformActions.compactMap { if case let .startVoice(id, _) = $0 { id } else { nil } }
            let id = try #require(started.last, "no dictation started: \(host.platformActions)", sourceLocation: sourceLocation)
            host.send(.voice(.text(words, id: id)))
            world.now += 0.5
            world.fnHeld = false
            host.send(.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: world.now), told))
            host.send(.voice(.finished(words, id: id)))
        }
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func afterChineseTheInputMethodPutInTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        #expect(rig.document == "你好", "\(field): \(rig.state)")
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "你好" + mark && rig.idle, "\(field) 你好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func theMagicKeyTwiceAfterChineseIsThePunctuationTwice(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.magicKey()
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "你好" + mark + mark && rig.idle, "\(field) 你好\(trigger)\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func afterAVoiceResultTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger, voice: true)
        try rig.speak("你好")
        #expect(rig.document == "你好", "\(field): \(rig.state)")
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "你好" + mark && rig.idle, "\(field) (spoken) 你好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func afterACandidatePickedWithADigitTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao", pick: KeyEvent(keyCode: 0x13, characters: "2"))
        #expect(rig.document == "拟好", "\(field): \(rig.state)")
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "拟好" + mark && rig.idle, "\(field) 拟好\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func afterChinesePunctuationTheInputMethodPutInTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let mark = try Self.mark(trigger)
        let after = Rig(field, trigger: trigger)
        after.pinyin("hao")
        after.type(",")
        #expect(after.document == "好，", "\(field): \(after.state)")
        after.magicKey()
        #expect(after.document == "好，" + mark && after.idle, "\(field) 好，\(trigger): \(after.state)")

        let alone = Rig(field, trigger: trigger)
        alone.type(",")
        #expect(alone.document == "，", "\(field): \(alone.state)")
        alone.magicKey()
        #expect(alone.document == "，" + mark && alone.idle, "\(field) ，\(trigger): \(alone.state)")
    }

    enum Since: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case leftArrow, rightArrow, upArrow, returnKey, backspace, tab, escape
        case shortcut
        case pointerDown
        case clickInTheApp
        case clickToldBySystem
        case fieldSwitch
        case appSwitch
        var testDescription: String { rawValue }

        func happen(in rig: Rig) {
            switch self {
            case .leftArrow: rig.press(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
            case .rightArrow: rig.press(KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}"))
            case .upArrow: rig.press(FakeHost.up)
            case .returnKey: rig.press(FakeHost.enter)
            case .backspace: rig.press(KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}"))
            case .tab: rig.press(FakeHost.tab)
            case .escape: rig.press(FakeHost.escape)
            case .shortcut:
                rig.press(KeyEvent(keyCode: 0x00, characters: "\u{01}", charactersIgnoringModifiers: "a", modifiers: .control))
            case .pointerDown: rig.host.send(.pointerDown)
            case .clickInTheApp: rig.host.send(.commit)
            case .clickToldBySystem: rig.world.clicked = true
            case .fieldSwitch:
                rig.host.send(.blur)
                rig.host.focus()
            case .appSwitch:
                rig.host.send(.blur)
                rig.host.app = "com.example.other"
                rig.host.focus()
            }
        }
    }

    @Test(arguments: Field.silent, Since.allCases)
    func afterSomethingSinceTheListOpens(field: Field, since: Since) throws {
        for trigger in Self.punctuationTriggers {
            let rig = Rig(field, trigger: trigger)
            rig.pinyin("nihao")
            #expect(rig.document == "你好", "\(field): \(rig.state)")
            since.happen(in: rig)
            #expect(rig.host.composer.input == .language(.chinese), "\(field) \(since): not in Chinese input")
            let before = rig.document
            rig.magicKey()
            let mark = try Self.mark(trigger)
            #expect(rig.listOpen && rig.document == before && !rig.document.hasSuffix(mark),
                    "\(field) 你好, \(since), \(trigger): \(rig.state)")
        }
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func whatWasTypedAfterTheChineseCounts(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.type("3")
        #expect(rig.document == "你好3", "\(field): \(rig.state)")
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "你好3" + mark && rig.idle, "\(field) 你好3\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func atASessionsStartTheListOpens(field: Field, trigger: String) {
        for document in ["", "你好"] {
            let rig = Rig(field, trigger: trigger, document: document)
            rig.magicKey()
            #expect(rig.listOpen && rig.document == document, "\(field) \(String(reflecting: document)) \(trigger): \(rig.state)")
        }
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func afterLatinTextTheInputMethodPutInTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao", pick: FakeHost.enter)
        #expect(rig.document == "nihao", "\(field): \(rig.state)")
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "nihao" + mark && rig.idle, "\(field) nihao\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent, punctuationTriggers)
    func afterASpaceTheMagicKeyIsThePunctuation(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.type(" ")
        #expect(rig.document == "你好 ", "\(field): \(rig.state)")
        rig.magicKey()
        let mark = try Self.mark(trigger)
        #expect(rig.document == "你好 " + mark && rig.idle, "\(field) 你好 \(trigger): \(rig.state)")
    }

    @Test(arguments: Field.silent)
    func theDefaultAtAfterWhatTheInputMethodPutInIsText(field: Field) {
        let chinese = Rig(field, trigger: "@")
        chinese.pinyin("nihao")
        chinese.magicKey()
        #expect(chinese.idle && chinese.document == "你好@", "\(field) 你好@: \(chinese.state)")

        let punctuated = Rig(field, trigger: "@")
        punctuated.pinyin("hao")
        punctuated.type(",")
        punctuated.magicKey()
        #expect(punctuated.idle && punctuated.document == "好，@", "\(field) 好，@: \(punctuated.state)")

        let latin = Rig(field, trigger: "@")
        latin.pinyin("nihao", pick: FakeHost.enter)
        #expect(latin.document == "nihao", "\(field): \(latin.state)")
        latin.magicKey()
        #expect(latin.idle && latin.document == "nihao@", "\(field) nihao@: \(latin.state)")

        let bang = Rig(field, trigger: "@")
        bang.pinyin("nihao")
        bang.type("!")
        #expect(bang.document == "你好！" && bang.idle, "\(field) 你好! with @: \(bang.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func whereTheFieldTellsTheCharacter244IsAsItWas(field: Field, trigger: String) throws {
        let mark = try Self.mark(trigger)
        let typed = Rig(field, trigger: trigger)
        typed.pinyin("nihao")
        typed.magicKey()
        #expect(typed.document == "你好" + mark && typed.idle, "\(field) 你好\(trigger): \(typed.state)")

        let there = Rig(field, trigger: trigger, document: "你好")
        there.magicKey()
        #expect(there.document == "你好" + mark && there.idle, "\(field) 你好\(trigger) (already there): \(there.state)")

        let empty = Rig(field, trigger: trigger)
        empty.magicKey()
        #expect(empty.listOpen && empty.document.isEmpty, "\(field) \(trigger) in an empty field: \(empty.state)")

        let spaced = Rig(field, trigger: trigger, document: "你好 ")
        spaced.magicKey()
        #expect(spaced.document == "你好 " + mark && spaced.idle, "\(field) 你好 \(trigger): \(spaced.state)")
    }

    @Test(arguments: Field.telling, punctuationTriggers)
    func whatTheFieldTellsDecidesOverWhatTheInputMethodPutIn(field: Field, trigger: String) throws {
        let mark = try Self.mark(trigger)
        let spaced = Rig(field, trigger: trigger)
        spaced.pinyin("nihao")
        spaced.host.document = "你好 "
        spaced.magicKey()
        #expect(spaced.document == "你好 " + mark && spaced.idle, "\(field) 你好 (the app's space) \(trigger): \(spaced.state)")

        let newline = Rig(field, trigger: trigger)
        newline.pinyin("nihao")
        newline.host.document = "你好\n"
        newline.magicKey()
        #expect(newline.listOpen && newline.document == "你好\n", "\(field) 你好⏎ (the app's newline) \(trigger): \(newline.state)")

        let atStart = Rig(field, trigger: trigger)
        atStart.pinyin("nihao")
        atStart.host.caretOffset = 0
        atStart.magicKey()
        #expect(atStart.listOpen && atStart.document == "你好", "\(field) |你好 \(trigger): \(atStart.state)")
    }
}
