import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MagicKeyAtStartAcceptanceTests {
    typealias Base = TriggerPunctuationAcceptanceTests

    static let plainTriggers = ["@"] + Base.otherTriggers
    static let punctuationTriggers = Base.punctuationTriggers
    static let allTriggers = plainTriggers + punctuationTriggers
    static let inputs: [Language] = [.chinese, .english]

    static func character(_ trigger: String, in input: Language) -> String {
        input == .chinese ? Base.punctuation[trigger] ?? trigger : trigger
    }

    static let starts: [(document: String, caret: Int?)] = [("", nil), ("hello\n", nil), ("你好\n", nil), ("hello", 0),
                                                             ("hello\nworld", 6)]
    static let elsewhere = ["hello", "Bob", "v2", "3", "x_", "e.g.", "hi ", "你好 ", "你好\u{3000}", "hi,", "hi?", "(",
                            "你好", "好，", "“你好”", "好……", "すし", "价格¥", "hello\nworld"]

    final class World: @unchecked Sendable {
        var config: Config
        var lastButton: TimeInterval?
        private var buttonIsNewest = false
        init(_ config: Config) { self.config = config }

        func buttonUsed(within seconds: TimeInterval) -> Bool {
            if buttonIsNewest { return seconds > 0 }
            return lastButton.map { ProcessInfo.processInfo.systemUptime - $0 < seconds } ?? false
        }

        func button() { lastButton = ProcessInfo.processInfo.systemUptime }

        func buttonJustBeforeTheNextKey() {
            button()
            buttonIsNewest = true
        }

        func keyTaken() { buttonIsNewest = false }
    }

    enum Field: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readable
        case macReads
        case unreadable
        case terminal
        case terminalMacReads
        case caretOnly
        var testDescription: String { rawValue }

        static let telling: [Field] = [.readable, .macReads]
        static let silent: [Field] = [.unreadable, .terminal, .terminalMacReads, .caretOnly]
        var isTerminal: Bool { self == .terminal || self == .terminalMacReads }
    }

    struct Rig {
        let host: FakeHost
        let world: World
        let field: Field
        let trigger: String

        init(_ field: Field, trigger: String, input: Language = .chinese, document: String = "", caret: Int? = nil,
             selection: Range<Int>? = nil, secure: Bool = false) {
            var config = Config.default
            config.inputLanguages = [.chinese, .english]
            config.defaultInput = input
            config.autocomplete = false
            config.commandTrigger = trigger
            let world = World(config)
            var services = SessionServices(loadSettings: { world.config })
            let engine = Base.RimeIcePunctuationEngine()
            services.levelOne = { .engine(engine) }
            services.buttonUsedWithin = { world.buttonUsed(within: $0) }
            services.pointerUsedWithin = { world.buttonUsed(within: $0) }
            let host = FakeHost(services: services)
            host.app = "com.example.editor"
            host.terminal = field.isTerminal
            host.tellsNoText = Field.silent.contains(field)
            host.readsWhatIsWanted = field == .macReads || field == .terminalMacReads
            host.appTypesKeys = true
            host.secure = secure
            host.document = document
            host.caretOffset = caret
            host.selection = selection
            host.focus()
            (self.host, self.world, self.field, self.trigger) = (host, world, field, trigger)
        }

        var document: String { host.document }
        var input: Input { host.composer.input }
        var listOpen: Bool { host.composer.draft == trigger && !(host.panel?.rows ?? []).isEmpty }
        var idle: Bool { host.composer.draft.isEmpty && !host.composer.isComposing && (host.panel?.rows ?? []).isEmpty }
        var state: String {
            "document \(String(reflecting: document)), draft \(String(reflecting: host.composer.draft)), "
                + "rows \((host.panel?.rows ?? []).map(\.text)), selection \(String(reflecting: host.composer.selection?.text))"
        }

        var told: FieldContext {
            switch field {
            case .readable, .macReads: return host.context
            case .terminal, .terminalMacReads, .unreadable:
                return FieldContext(read: [.secure], secure: host.secure, beforeCaret: .unknown, text: nil)
            case .caretOnly:
                return FieldContext(read: [.secure, .selectedRange, .beforeCaret], secure: host.secure,
                                    selectedRange: host.caret..<host.caret, beforeCaret: .unknown, text: nil)
            }
        }

        @discardableResult
        func press(_ key: KeyEvent) -> Bool {
            defer { world.keyTaken() }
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
                } else if MagicKeyAtStartAcceptanceTests.allTriggers.contains(symbol) {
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

        func clickRow(showing text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
            let rows = host.panel?.rows ?? []
            let row = try #require(rows.firstIndex { $0.text == text }, "no row \(text): \(rows.map(\.text))",
                                   sourceLocation: sourceLocation)
            world.button()
            host.send(.pick(row))
            world.button()
        }

        func clickInTheField() {
            world.button()
            host.send(.pointerDown)
            world.button()
        }

        func newField(_ own: String) {
            host.send(.blur)
            host.app = "com.example.other"
            host.document = own
            host.caretOffset = nil
            host.focus()
        }
    }

    static func check(_ rig: Rig, types input: Language, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try #require(rig.input == .language(input), "the field starts in \(input) input (\(rig.input))", sourceLocation: sourceLocation)
    }

    @Test(arguments: Field.telling, allTriggers)
    func atTheStartTheListOpens(field: Field, trigger: String) throws {
        for input in Self.inputs {
            for start in Self.starts {
                let rig = Rig(field, trigger: trigger, input: input, document: start.document, caret: start.caret)
                try Self.check(rig, types: input)
                rig.magicKey()
                #expect(rig.listOpen && rig.document == start.document,
                        "\(field), \(input): \(String(reflecting: start.document)) caret \(String(describing: start.caret)), then \(trigger): \(rig.state)")
            }
        }
    }

    @Test(arguments: Field.allCases, allTriggers)
    func afterReturnTypedTheListOpens(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger, input: .english)
        try Self.check(rig, types: .english)
        rig.type("hello")
        rig.press(FakeHost.enter)
        rig.host.document += "\n"
        rig.magicKey()
        #expect(rig.listOpen && rig.document == "hello\n", "\(field): hello⏎\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, allTriggers)
    func elsewhereTheKeyTypesItsOwnCharacter(field: Field, trigger: String) throws {
        for input in Self.inputs {
            for document in Self.elsewhere {
                let rig = Rig(field, trigger: trigger, input: input, document: document)
                try Self.check(rig, types: input)
                rig.magicKey()
                let typed = Self.character(trigger, in: input)
                #expect(rig.document == document + typed && rig.idle,
                        "\(field), \(input): \(String(reflecting: document)) then \(trigger), \(String(reflecting: typed)) wanted: \(rig.state)")
            }
        }
    }

    @Test(arguments: allTriggers)
    func theKeyTypesWhatItTypesWhereAnotherSymbolIsTheMagicKey(trigger: String) throws {
        let other = trigger == "~" ? "@" : "~"
        for input in Self.inputs {
            for document in Self.elsewhere {
                let plain = Rig(.readable, trigger: other, input: input, document: document)
                plain.press(Base.key(trigger))
                let magic = Rig(.readable, trigger: trigger, input: input, document: document)
                magic.magicKey()
                #expect(plain.idle && plain.document == document + Self.character(trigger, in: input),
                        "the premise, \(input): \(String(reflecting: document)) then \(trigger), \(other) the magic key: \(plain.state)")
                #expect(magic.document == plain.document && magic.idle,
                        "\(input): \(String(reflecting: document)) then \(trigger) as the magic key: \(magic.state); not the magic key: \(plain.state)")
            }
        }
    }

    @Test(arguments: Field.telling, allTriggers)
    func typedBeforeTheCaretTheKeyTypesItsOwnCharacter(field: Field, trigger: String) throws {
        let chinese = Self.character(trigger, in: .chinese)
        for (words, input) in [("hello", Language.english), ("hi ", .english)] {
            let rig = Rig(field, trigger: trigger, input: input)
            try Self.check(rig, types: input)
            rig.type(words)
            try #require(rig.document == words, "\(field): \(rig.state)")
            rig.magicKey()
            #expect(rig.document == words + trigger && rig.idle, "\(field), \(input): \(words)\(trigger): \(rig.state)")
        }

        let picked = Rig(field, trigger: trigger)
        try Self.check(picked, types: .chinese)
        picked.pinyin("xiexie")
        try #require(picked.document == "谢谢", "\(field): \(picked.state)")
        picked.magicKey()
        #expect(picked.document == "谢谢" + chinese && picked.idle, "\(field): 谢谢\(trigger): \(picked.state)")

        let spaced = Rig(field, trigger: trigger)
        spaced.pinyin("nihao")
        spaced.type(" ")
        try #require(spaced.document == "你好 ", "\(field): \(spaced.state)")
        spaced.magicKey()
        #expect(spaced.document == "你好 " + chinese && spaced.idle, "\(field): 你好 \(trigger): \(spaced.state)")

        let asTyped = Rig(field, trigger: trigger)
        asTyped.pinyin("nihao", pick: FakeHost.enter)
        try #require(asTyped.document == "nihao", "\(field): \(asTyped.state)")
        asTyped.magicKey()
        #expect(asTyped.document == "nihao" + chinese && asTyped.idle, "\(field): nihao\(trigger): \(asTyped.state)")
    }

    @Test(arguments: Field.telling, allTriggers)
    func theKeyTwiceAfterChineseIsItsCharacterTwice(field: Field, trigger: String) {
        let rig = Rig(field, trigger: trigger)
        rig.pinyin("nihao")
        rig.magicKey()
        rig.magicKey()
        let typed = Self.character(trigger, in: .chinese)
        #expect(rig.document == "你好" + typed + typed && rig.idle, "\(field): 你好\(trigger)\(trigger): \(rig.state)")
    }

    @Test(arguments: Field.telling, allTriggers)
    func anAddressGoesInAsTyped(field: Field, trigger: String) throws {
        let rig = Rig(field, trigger: trigger, input: .english, document: "Bob")
        try Self.check(rig, types: .english)
        rig.magicKey()
        rig.type("example.com")
        #expect(rig.document == "Bob" + trigger + "example.com" && rig.idle, "\(field): \(rig.state)")
    }

    @Test(arguments: Field.telling, allTriggers)
    func aSelectionIsWhatTheCommandWorksOn(field: Field, trigger: String) throws {
        for input in Self.inputs {
            for (document, selected) in [("hello world", 6..<11), ("helloworld", 5..<10), ("hello\nworld", 6..<11)] {
                let rig = Rig(field, trigger: trigger, input: input, document: document, selection: selected)
                try Self.check(rig, types: input)
                rig.magicKey()
                #expect(rig.listOpen && rig.document == document && rig.host.composer.selection?.text == "world",
                        "\(field), \(input): \(String(reflecting: document)) with world selected, then \(trigger): \(rig.state)")
            }
        }
    }

    @Test(arguments: Field.silent, allTriggers)
    func whereTheFieldTellsNothingWhatWasTypedStraightInCounts(field: Field, trigger: String) throws {
        for words in ["hello", "hi "] {
            let rig = Rig(field, trigger: trigger, input: .english)
            try Self.check(rig, types: .english)
            rig.type(words)
            try #require(rig.document == words, "\(field): \(rig.state)")
            rig.magicKey()
            #expect(rig.document == words + trigger && rig.idle, "\(field), English: \(words)\(trigger): \(rig.state)")
        }

        let chinese = Self.character(trigger, in: .chinese)
        let digit = Rig(field, trigger: trigger)
        try Self.check(digit, types: .chinese)
        digit.type("3")
        try #require(digit.document == "3", "\(field): \(digit.state)")
        digit.magicKey()
        #expect(digit.document == "3" + chinese && digit.idle, "\(field), Chinese: 3\(trigger): \(digit.state)")

        let spaced = Rig(field, trigger: trigger)
        spaced.pinyin("nihao")
        spaced.type(" ")
        try #require(spaced.document == "你好 ", "\(field): \(spaced.state)")
        spaced.magicKey()
        #expect(spaced.document == "你好 " + chinese && spaced.idle, "\(field), Chinese: 你好 \(trigger): \(spaced.state)")
    }

    @Test(arguments: Field.silent, allTriggers)
    func whereTheFieldTellsNothingWhatTheInputMethodPutInCounts(field: Field, trigger: String) throws {
        let typed = Self.character(trigger, in: .chinese)
        let picks: [(letters: String, pick: KeyEvent, put: String)] = [
            ("nihao", FakeHost.space, "你好"), ("nihao", KeyEvent(keyCode: 0x13, characters: "2"), "拟好"),
            ("nihao", FakeHost.enter, "nihao"),
        ]
        for (letters, pick, put) in picks {
            let rig = Rig(field, trigger: trigger)
            try Self.check(rig, types: .chinese)
            rig.pinyin(letters, pick: pick)
            try #require(rig.document == put, "\(field): \(rig.state)")
            rig.magicKey()
            #expect(rig.document == put + typed && rig.idle, "\(field): \(put) put in, then \(trigger): \(rig.state)")
        }

        for (before, put) in [("", "，"), ("hao", "好，")] {
            let rig = Rig(field, trigger: trigger)
            if !before.isEmpty { rig.pinyin(before) }
            rig.type(",")
            try #require(rig.document == put, "\(field): \(rig.state)")
            rig.magicKey()
            #expect(rig.document == put + typed && rig.idle, "\(field): \(put) put in, then \(trigger): \(rig.state)")
        }
    }

    @Test(arguments: Field.silent, allTriggers)
    func aCandidatePickedWithTheMouseCountsAsOnePickedWithAKey(field: Field, trigger: String) throws {
        let typed = Self.character(trigger, in: .chinese)
        for (word, key) in [("拟好", KeyEvent(keyCode: 0x13, characters: "2")), ("你好", FakeHost.space)] {
            let byKey = Rig(field, trigger: trigger)
            byKey.pinyin("nihao", pick: key)
            try #require(byKey.document == word, "\(field): \(byKey.state)")
            byKey.magicKey()

            let clicked = Rig(field, trigger: trigger)
            try Self.check(clicked, types: .chinese)
            clicked.type("nihao")
            try clicked.clickRow(showing: word)
            try #require(clicked.document == word && clicked.idle, "\(field): \(word) clicked: \(clicked.state)")
            clicked.magicKey()
            #expect(clicked.document == word + typed && clicked.idle, "\(field): \(word) clicked, then \(trigger): \(clicked.state)")
            #expect(clicked.document == byKey.document, "\(field): clicked \(clicked.state); picked with a key \(byKey.state)")
        }
    }

    @Test(arguments: Field.silent, allTriggers)
    func whereNothingIsKnownTheListOpens(field: Field, trigger: String) throws {
        for input in Self.inputs {
            for document in ["hello", "你好"] {
                let rig = Rig(field, trigger: trigger, input: input, document: document)
                try Self.check(rig, types: input)
                rig.magicKey()
                #expect(rig.listOpen && rig.document == document, "\(field), \(input): \(document) there, then \(trigger): \(rig.state)")
            }
        }

        let typedThenClick = Rig(field, trigger: trigger, input: .english)
        typedThenClick.type("hello")
        typedThenClick.clickInTheField()
        typedThenClick.magicKey()
        #expect(typedThenClick.listOpen && typedThenClick.document == "hello",
                "\(field): hello, a click, then \(trigger): \(typedThenClick.state)")

        let putThenClick = Rig(field, trigger: trigger)
        putThenClick.pinyin("nihao")
        putThenClick.clickInTheField()
        try Self.check(putThenClick, types: .chinese)
        putThenClick.magicKey()
        #expect(putThenClick.listOpen && putThenClick.document == "你好",
                "\(field): 你好, a click, then \(trigger): \(putThenClick.state)")

        let newField = Rig(field, trigger: trigger, input: .english)
        newField.type("hello")
        newField.newField("你好")
        newField.magicKey()
        #expect(newField.listOpen && newField.document == "你好", "\(field): hello, then a new field, then \(trigger): \(newField.state)")
    }

    @Test(arguments: allTriggers)
    func underSecureInputTheKeyGoesInAsTyped(trigger: String) throws {
        for input in Self.inputs {
            let rig = Rig(.readable, trigger: trigger, input: input, secure: true)
            rig.magicKey()
            #expect(rig.document == trigger && rig.idle, "\(input): \(trigger) under secure input: \(rig.state)")
        }
    }

    @Test(arguments: allTriggers)
    func theMagicKeyAsksForTheCharacterBeforeTheCaret(trigger: String) throws {
        for input in Self.inputs {
            let rig = Rig(.readable, trigger: trigger, input: input)
            try Self.check(rig, types: input)
            rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
            func wants(_ what: String) {
                let wants = rig.host.session.fieldWants(for: Base.key(trigger), given: FieldContext(read: .secure))
                #expect(wants.contains(.beforeCaret), "\(input), \(trigger) \(what): \(wants)")
            }
            wants("with nothing typed")
            rig.type("3")
            wants("after 3 typed")
            if input == .chinese {
                rig.pinyin("nihao")
                wants("after 你好 put in")
            } else {
                rig.press(FakeHost.enter)
                wants("after Return")
            }
        }
    }

    @Test(arguments: allTriggers)
    func aTerminalReadsNothingForTheMagicKey(trigger: String) throws {
        for input in Self.inputs {
            let rig = Rig(.terminal, trigger: trigger, input: input)
            try Self.check(rig, types: input)
            let wants = rig.host.session.fieldWants(for: Base.key(trigger), given: FieldContext(read: .secure))
            #expect(!wants.contains(.beforeCaret) && !wants.contains(.selection), "\(input), \(trigger) in a terminal: \(wants)")
        }
    }
}
