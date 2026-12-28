import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SystemKeysKeepTheCommandAcceptanceTests {
    struct SystemKey: Sendable, CustomTestStringConvertible {
        let name: String, code: UInt16, characters: String, modifiers: Modifiers

        var testDescription: String { name }
        var isScreenshot: Bool { SystemKey.screenshots.contains { $0.name == name } }

        func event(also more: Modifiers = [], held: Bool = false) -> KeyEvent {
            KeyEvent(keyCode: code, characters: characters, modifiers: modifiers.union(more), isRepeat: held)
        }

        static let switches = [
            SystemKey(name: "⌘Tab", code: 0x30, characters: "\t", modifiers: .command),
            SystemKey(name: "⇧⌘Tab", code: 0x30, characters: "\u{19}", modifiers: [.shift, .command]),
            SystemKey(name: "⌘`", code: 0x32, characters: "`", modifiers: .command),
            SystemKey(name: "⇧⌘`", code: 0x32, characters: "~", modifiers: [.shift, .command]),
            SystemKey(name: "⌘§", code: 0x0A, characters: "§", modifiers: .command),
            SystemKey(name: "⇧⌘§", code: 0x0A, characters: "±", modifiers: [.shift, .command]),
        ]
        static let screenshots = [("3", UInt16(0x14), "#", "\u{1B}"), ("4", 0x15, "$", "\u{1C}"), ("5", 0x17, "%", "\u{1D}"), ("6", 0x16, "^", "\u{1E}")].flatMap {
            [SystemKey(name: "⇧⌘" + $0.0, code: $0.1, characters: $0.2, modifiers: [.shift, .command]),
             SystemKey(name: "⌃⇧⌘" + $0.0, code: $0.1, characters: $0.3, modifiers: [.control, .shift, .command])]
        }
        static let all = switches + screenshots
    }

    enum Opening: CaseIterable, Sendable {
        case typed, combination

        var key: KeyEvent {
            self == .typed ? TriggerPunctuationAcceptanceTests.key("~") : KeyEvent(keyCode: VirtualKey.space, characters: " ", modifiers: .command)
        }
    }

    struct Draft: Sendable, CustomTestStringConvertible {
        let name: String, keys: String, draft: String
        var chinese = false, open = "", then: [KeyEvent] = []

        var testDescription: String { name }

        static let alone = Draft(name: "only the magic key", keys: "", draft: "~")
        static let halfAName = Draft(name: "half a name", keys: "tr", draft: "~tr")
        static let secondRow = Draft(name: "half a name, the second row", keys: "tr", draft: "~tr", then: [FakeHost.down])
        static let words = Draft(name: "a command with words", keys: "translate good morn", draft: "~translate good morn")
        static let caret = Draft(name: "the caret in the words", keys: "translate good morn", draft: "~translate good morn",
                                 then: Array(repeating: KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"), count: 5))
        static let sentence = Draft(name: "a sentence", keys: "what is the capital of", draft: "~what is the capital of")
        static let picked = Draft(name: "Chinese words", keys: "translate nihao ", draft: "~translate 你好", chinese: true)
        static let pinyin = Draft(name: "open pinyin", keys: "translate nihao jintian", draft: "~translate 你好", chinese: true, open: "jintian")
        static let note = Draft(name: "a note", keys: "note buy milk", draft: "~note buy milk")

        static let runs = [words, caret, sentence, picked, pinyin]
        static let all = [alone, halfAName, secondRow, note] + runs
    }

    struct Seen: Equatable, CustomStringConvertible {
        let draft: String, tail: Int, open: String, preedit: String, panel: PanelModel?

        init(_ host: FakeHost) {
            (draft, tail, open) = (host.composer.draft, host.composer.cursorTailCount, host.composer.engineState.preedit)
            (preedit, panel) = (host.preedit, host.comparablePanel)
        }

        var description: String {
            "\(draft.debugDescription), \(tail) after the caret, open \(open.debugDescription), shown \(preedit.debugDescription), "
                + "\(panel.map { "\($0.rows.count) rows" } ?? "no panel")"
        }
    }

    final class Field {
        let host: FakeHost
        let model = OneAtAcceptanceTests.Model()
        var time: TimeInterval = 100

        init(_ opening: Opening = .typed, input: Language = .english, chord: KeyShortcut? = nil) {
            var config = Config.default
            config.uiLanguage = "en"
            config.commandTrigger = "~"
            config.magicChord = chord ?? (opening == .combination ? KeyShortcut(keyCode: VirtualKey.space, modifiers: .command, name: "⌘Space") : nil)
            config.setOrder(input == .korean ? [Language.korean, .english] : [.chinese, .english])
            config.setOrder([OutputLanguage.english, .chinese])
            config.defaultInput = input
            config.provider = .apple
            config.claudeInBackground = false
            config.rememberQuestions = false
            let fixed = config, engine = FakeEngine()
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model), loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            services.programInstalled = { _ in true }
            (services.hangulTables, services.usableLanguages) = ({ PackData.hangul }, { $0 })
            host = FakeHost(services: services)
            host.appTypesKeys = true
            host.focus()
        }

        var language: Language { host.composer.inputLanguage }

        func type(_ text: String) {
            for character in text { host.press(character == " " ? FakeHost.space : k(String(character))) }
        }

        private static let holds: [(Modifiers, Key.ModifierKind)] = [(.control, .control), (.shift, .shift), (.command, .command)]

        func hold(_ modifiers: Modifiers, also more: Modifiers = [], order: [Key.ModifierKind] = [.control, .shift, .command]) {
            var held = more
            for kind in order where modifiers.contains(Modifiers.kind(kind)) {
                held.formUnion([Modifiers.kind(kind), Modifiers.side(.left, of: kind)])
                time += 0.05
                host.modifiers(ModifierChange(key: .modifier(kind, .left), modifiers: held, timestamp: time))
            }
        }

        func letGo(_ modifiers: Modifiers, also more: Modifiers = [], order: [Key.ModifierKind] = [.command, .shift, .control]) {
            var held = more
            for kind in order where modifiers.contains(Modifiers.kind(kind)) { held.formUnion([Modifiers.kind(kind), Modifiers.side(.left, of: kind)]) }
            for kind in order where modifiers.contains(Modifiers.kind(kind)) {
                held.subtract([Modifiers.kind(kind), Modifiers.side(.left, of: kind)])
                time += 0.05
                host.modifiers(ModifierChange(key: .modifier(kind, .left), modifiers: held, timestamp: time))
            }
        }

        @discardableResult
        func press(_ key: SystemKey, also more: Modifiers = [], repeats: Int = 0) -> [Bool] {
            hold(key.modifiers, also: more)
            return (0...repeats).map { host.press(key.event(also: more, held: $0 > 0)) }
        }

        func comeBack() {
            host.send(.blur)
            host.focus()
        }

        func runs() async -> String? {
            if host.composer.engineState.isComposing { host.press(FakeHost.space) }
            host.press(FakeHost.enter)
            guard host.composer.isLevelTwo else { return nil }
            await host.settled { !model.requests.isEmpty }
            return model.requests.first?.prompt
        }
    }

    static let locks: [Modifiers] = [[], .capsLock]
    static let whereShiftIsTapped: [Draft?] = [nil, .alone, .words, .picked]

    static func field(_ draft: Draft, _ opening: Opening, sourceLocation: SourceLocation = #_sourceLocation) throws -> Field {
        let field = Field(opening, input: draft.chinese ? .chinese : .english)
        field.host.press(opening.key)
        field.type(draft.keys)
        for key in draft.then { field.host.press(key) }
        let seen = Seen(field.host)
        try #require(seen.draft == draft.draft && seen.open == draft.open && seen.panel != nil && field.host.document.isEmpty,
                     "the premise: \(seen); the field holds \(field.host.document.debugDescription)", sourceLocation: sourceLocation)
        return field
    }

    static func expectNothingChanged(_ field: Field, _ before: Seen, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let now = Seen(field.host)
        #expect(now == before, "\(note): \(now); before: \(before)", sourceLocation: sourceLocation)
        #expect(field.host.document.isEmpty && field.host.marked.isEmpty, "\(note): the field holds \(field.host.document.debugDescription)",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: SystemKey.all, Opening.allCases)
    func theKeyIsMacOSsAndTheCommandStaysAsItIs(key: SystemKey, opening: Opening) throws {
        for draft in Draft.all {
            for more in Self.locks {
                for repeats in [0, 3] {
                    let field = try Self.field(draft, opening), before = Seen(field.host)
                    let note = "\(draft.name), Caps Lock \(more.contains(.capsLock)), \(repeats) repeats"
                    let taken = field.press(key, also: more, repeats: repeats)
                    #expect(!taken.contains(true), "\(note): taken: \(taken)")
                    Self.expectNothingChanged(field, before, note)
                    field.letGo(key.modifiers, also: more)
                    Self.expectNothingChanged(field, before, note + ", the keys let go")
                }
            }
        }
    }

    @Test(arguments: SystemKey.all, Opening.allCases)
    func theCommandShowsAgainWhenTheFieldHasTheFocusAgain(key: SystemKey, opening: Opening) throws {
        for draft in Draft.all where draft.name != Draft.note.name {
            for letGoFirst in [true, false] {
                let field = try Self.field(draft, opening), before = Seen(field.host), note = "\(draft.name), let go first: \(letGoFirst)"
                field.press(key)
                if letGoFirst { field.letGo(key.modifiers) }
                field.host.send(.blur)
                #expect(field.host.panel == nil && field.host.document.isEmpty, "\(note), away: \(field.host.document.debugDescription)")
                field.host.focus()
                if !letGoFirst { field.letGo(key.modifiers) }
                Self.expectNothingChanged(field, before, note)
            }
        }
    }

    @Test(arguments: SystemKey.all, Opening.allCases)
    func returnRunsTheCommandAfterwards(key: SystemKey, opening: Opening) async throws {
        for draft in Draft.runs {
            let usual = try Self.field(draft, opening)
            let expected = try #require(await usual.runs(), "\(draft.name): the premise: nothing asked")
            for away in key.isScreenshot ? [false, true] : [true] {
                let field = try Self.field(draft, opening), note = "\(draft.name), the field was left: \(away)"
                field.press(key)
                field.letGo(key.modifiers)
                if away { field.comeBack() }
                let sent = await field.runs()
                #expect(sent == expected, "\(note): \(sent ?? "nothing asked"); expected \(expected)")
                #expect(field.host.document.isEmpty, "\(note): \(field.host.document.debugDescription)")
            }
        }
    }

    @Test(arguments: SystemKey.all, Opening.allCases)
    func typingGoesOnAfterwards(key: SystemKey, opening: Opening) async throws {
        let rest: [(Draft, String)] = [(.alone, "translate good morning"), (.halfAName, "anslate good morning"), (.words, "ing"), (.caret, "very ")]
        for (draft, more) in rest {
            let usual = try Self.field(draft, opening)
            usual.type(more)
            let seen = Seen(usual.host), expected = await usual.runs()
            try #require(expected != nil, "\(draft.name): the premise: nothing asked")
            for away in key.isScreenshot ? [false, true] : [true] {
                let field = try Self.field(draft, opening), note = "\(draft.name), the field was left: \(away)"
                field.press(key)
                field.letGo(key.modifiers)
                if away { field.comeBack() }
                field.type(more)
                #expect(Seen(field.host) == seen, "\(note): \(Seen(field.host)); expected \(seen)")
                let sent = await field.runs()
                #expect(sent == expected, "\(note): \(sent ?? "nothing asked"); expected \(expected ?? "")")
            }
        }
    }

    @Test(arguments: SystemKey.screenshots, whereShiftIsTapped)
    func aScreenshotKeyNeverSwitchesTheLanguage(key: SystemKey, draft: Draft?) throws {
        let orders: [[Key.ModifierKind]] = [[.shift, .command, .control], [.command, .shift, .control], [.control, .command, .shift]]
        for down in orders {
            for up in orders {
                let field = try draft.map { try Self.field($0, .typed) } ?? Field(), language = field.language, note = "\(down) down, \(up) up"
                field.hold(key.modifiers, order: down)
                field.host.press(key.event())
                field.letGo(key.modifiers, order: up)
                #expect(field.language == language, "\(note): \(field.language)")
                field.hold(.shift)
                field.letGo(.shift)
                #expect(field.language != language, "\(note): a tap of Shift alone doesn't switch any more")
            }
        }
    }

    static func key(_ name: String, _ code: UInt16, _ characters: String, _ modifiers: Modifiers) -> SystemKey {
        SystemKey(name: name, code: code, characters: characters, modifiers: modifiers)
    }

    static let endTheCommand = [
        key("⌘A", 0x00, "a", .command), key("⌘Z", 0x06, "z", .command), key("⇧⌘Z", 0x06, "Z", [.shift, .command]), key("⌘S", 0x01, "s", .command),
        key("⌘W", 0x0D, "w", .command), key("⌘C", 0x08, "c", .command), key("⌘3", 0x14, "3", .command), key("⌘4", 0x15, "4", .command),
        key("⌃⌘4", 0x15, "4", [.control, .command]), key("⌥⇧⌘4", 0x15, "$", [.option, .shift, .command]), key("⇧⌘2", 0x13, "@", [.shift, .command]),
        key("⇧⌘7", 0x1A, "&", [.shift, .command]), key("⌥⌘Tab", 0x30, "\t", [.option, .command]), key("⌃⌘Tab", 0x30, "\t", [.control, .command]),
        key("⌥⌘`", 0x32, "`", [.option, .command]), key("⌃⌘`", 0x32, "`", [.control, .command]),
    ]
    static let tab = key("Tab", 0x30, "\t", []), optionTab = key("⌥Tab", 0x30, "\t", .option), controlTab = key("⌃Tab", 0x30, "\t", .control)

    @Test(arguments: endTheCommand, Opening.allCases)
    func everyOtherKeyWithCommandEndsTheCommandAsBefore(key: SystemKey, opening: Opening) throws {
        let trigger = opening == .typed ? "~" : ""
        for (draft, left) in [(Draft.words, ""), (.picked, ""), (.halfAName, trigger + "tr"), (.alone, trigger)] {
            let field = try Self.field(draft, opening)
            #expect(field.press(key) == [false], "\(draft.name): taken")
            #expect(field.host.document == left, "\(draft.name): the field holds \(field.host.document.debugDescription), not \(left.debugDescription)")
            #expect(field.host.composer.draft.isEmpty && !field.host.composer.isComposing && field.host.panel == nil, "\(draft.name): \(Seen(field.host))")
        }
    }

    @Test(arguments: Opening.allCases)
    func commandReturnAndCommandVDoAsBefore(opening: Opening) async throws {
        let usual = try Self.field(.words, opening), ran = try Self.field(.words, opening), pasted = try Self.field(.words, opening)
        let expected = try #require(await usual.runs())
        #expect(ran.press(Self.key("⌘Return", VirtualKey.returnKey, "\r", .command)) == [true] && ran.host.composer.isLevelTwo, "\(Seen(ran.host))")
        await ran.host.settled { !ran.model.requests.isEmpty }
        #expect(ran.model.requests.first?.prompt == expected, "\(ran.model.requests.first?.prompt ?? "nothing asked")")
        pasted.host.clipboard = .text("ing")
        #expect(pasted.press(Self.key("⌘V", 0x09, "v", .command)) == [true] && pasted.host.composer.draft == "~translate good morning", "\(Seen(pasted.host))")
        #expect(ran.host.document.isEmpty && pasted.host.document.isEmpty)
    }

    @Test(arguments: Opening.allCases)
    func tabWithoutCommandDoesAsBefore(opening: Opening) throws {
        for key in [Self.tab, Self.optionTab, Self.controlTab] {
            let words = try Self.field(.words, opening), before = Seen(words.host)
            #expect(words.press(key) == [true], "\(key.name)")
            Self.expectNothingChanged(words, before, key.name)
            let name = try Self.field(.halfAName, opening)
            #expect(name.press(key) == [true], "\(key.name)")
            #expect(name.host.composer.draft == (key.name == Self.tab.name ? "~translate " : "~tr") && name.host.document.isEmpty, "\(key.name): \(Seen(name.host))")
        }
        let first = try Self.field(.alone, opening), stays = try Self.field(.alone, opening), before = Seen(stays.host), ended = try Self.field(.alone, opening)
        #expect(first.press(Self.tab) == [true] && first.host.composer.draft == "~improve ", "\(Seen(first.host))")
        #expect(stays.press(Self.optionTab) == [true])
        Self.expectNothingChanged(stays, before, Self.optionTab.name)
        #expect(ended.press(Self.controlTab) == [false] && ended.host.panel == nil, "\(Seen(ended.host))")
        #expect(ended.host.document == (opening == .typed ? "~" : ""), "\(ended.host.document.debugDescription)")
    }

    @Test(arguments: SystemKey.all)
    func outsideACommandNothingChanges(key: SystemKey) {
        for (input, typed, document) in [(Language.english, "", ""), (.english, "hello", "hello"), (.chinese, "", ""), (.chinese, "nihao", ""), (.chinese, "nihao ", "你好")] {
            let field = Field(input: input), note = "\(input), \(typed.debugDescription)"
            field.type(typed)
            let before = Seen(field.host)
            #expect(field.press(key) == [false], "\(note): taken")
            field.letGo(key.modifiers)
            for moment in ["at once", "after the field was left"] {
                #expect(Seen(field.host) == before && field.host.document == document,
                        "\(note), \(moment): \(Seen(field.host)), the field holds \(field.host.document.debugDescription); before: \(before)")
                field.comeBack()
            }
        }
    }

    @Test(arguments: SystemKey.all)
    func aResultStaysUntilTheFieldIsLeft(key: SystemKey) async throws {
        for answered in [false, true] {
            for draft in [Draft.words, .sentence] {
                let field = try Self.field(draft, .typed), note = "\(draft.name), answered: \(answered)"
                field.host.press(FakeHost.enter)
                if answered { try #require(await field.host.settled { field.host.composer.phase == .choosing }, "\(note): no answer") }
                let before = Seen(field.host), phase = field.host.composer.phase
                try #require(field.host.composer.isLevelTwo, "\(note): the premise: \(before)")
                #expect(field.press(key) == [false], "\(note): taken")
                field.letGo(key.modifiers)
                Self.expectNothingChanged(field, before, note)
                #expect(field.host.composer.phase == phase, "\(note): \(field.host.composer.phase)")
                field.comeBack()
                #expect(field.host.panel == nil && !field.host.composer.isComposing && field.host.document.isEmpty, "\(note), the field was left: \(Seen(field.host))")
            }
        }
    }

    @Test func aCombinationOnTheSameKeyIsStillTheMagicKey() {
        let field = Field(chord: KeyShortcut(keyCode: 0x32, modifiers: .command, name: "⌘`")), grave = SystemKey.switches[2], back = SystemKey.switches[3]
        #expect(field.press(grave) == [true] && field.host.composer.draft == "~" && field.host.panel != nil, "\(Seen(field.host))")
        field.letGo(grave.modifiers)
        field.type("tr")
        let before = Seen(field.host)
        #expect(field.press(grave) == [true])
        field.letGo(grave.modifiers)
        Self.expectNothingChanged(field, before, grave.name)
        #expect(field.press(back) == [false])
        field.letGo(back.modifiers)
        Self.expectNothingChanged(field, before, back.name)
    }

    @Test(arguments: SystemKey.all)
    func aCommandOnASelectionKeepsIt(key: SystemKey) async throws {
        func onTheSelection() throws -> Field {
            let field = Field()
            (field.host.document, field.host.selection) = ("one two", 4..<7)
            field.host.press(Opening.typed.key)
            field.type("improve shorter")
            try #require(field.host.composer.selection?.text == "two" && field.host.composer.draft == "~improve shorter", "the premise: \(Seen(field.host))")
            return field
        }
        let expected = try #require(await onTheSelection().runs()), field = try onTheSelection(), before = Seen(field.host)
        field.press(key)
        field.letGo(key.modifiers)
        field.comeBack()
        #expect(Seen(field.host) == before && field.host.composer.selection?.text == "two", "\(Seen(field.host)); before: \(before)")
        #expect(field.host.document == "one two" && field.host.selection == 4..<7, "\(field.host.document.debugDescription)")
        let sent = await field.runs()
        #expect(sent == expected, "\(sent ?? "nothing asked"); expected \(expected)")
    }

    enum Leaving: Sendable, CaseIterable, CustomTestStringConvertible {
        case byAClick, bySystemKey(SystemKey)

        static let allCases = [Leaving.byAClick] + SystemKey.all.map { .bySystemKey($0) }

        var testDescription: String {
            if case let .bySystemKey(key) = self { return key.name }
            return "a click away"
        }

        func leave(_ field: Field, _ note: String) {
            if case let .bySystemKey(key) = self {
                let before = Seen(field.host)
                #expect(field.press(key) == [false], "\(note): taken")
                field.letGo(key.modifiers)
                let now = Seen(field.host)
                #expect(now.preedit == before.preedit && now.panel == before.panel && field.host.document.isEmpty,
                        "\(note): \(Seen(field.host)); before: \(before)")
            }
            field.host.send(.blur)
            #expect(field.host.panel == nil && field.host.document.isEmpty, "\(note), away: \(field.host.document.debugDescription)")
        }
    }

    static let accent: KeyEvent = {
        var event = KeyEvent(keyCode: 0x0E, characters: "´")
        event.isDeadKey = true
        return event
    }()

    @Test(arguments: Leaving.allCases, Opening.allCases)
    func anAccentThatWaitsStaysInTheCommand(leaving: Leaving, opening: Opening) async throws {
        for (draft, whole, shown) in [(Draft.words, "~translate good morn´", "good morn´"), (.caret, "~translate good´ morn", "good´ morn"),
                                      (.sentence, "~what is the capital of´", "what is the capital of´"), (.halfAName, "~tr´", "tr´")] {
            let field = try Self.field(draft, opening), note = draft.name
            field.host.press(Self.accent)
            let before = Seen(field.host)
            try #require(field.host.composer.pendingAccent == "´" && before.preedit.hasSuffix(shown), "\(note): the premise: \(before)")
            leaving.leave(field, note)
            field.host.focus()
            #expect(field.host.composer.draft == whole && field.host.composer.pendingAccent == nil && field.host.document.isEmpty,
                    "\(note): \(Seen(field.host)), the field holds \(field.host.document.debugDescription)")
            #expect(field.host.preedit.hasSuffix(shown) && field.host.composer.cursorTailCount == before.tail && field.host.panel != nil,
                    "\(note): \(Seen(field.host)); before: \(before)")
            guard field.host.composer.draft == whole, draft.name != Draft.halfAName.name else { continue }
            let sent = await field.runs()
            #expect(sent?.contains(shown) == true, "\(note): \(sent ?? "nothing asked")")
        }
    }

    @Test(arguments: Leaving.allCases, Opening.allCases)
    func aKoreanSyllableStaysInTheCommand(leaving: Leaving, opening: Opening) async throws {
        func korean() -> Field {
            let field = Field(opening, input: .korean)
            field.host.press(opening.key)
            field.type("translate ")
            for (code, letter) in [(UInt16(0x05), "g"), (0x28, "k"), (0x01, "s")] { field.host.press(KeyEvent(keyCode: code, characters: letter)) }
            return field
        }
        let usual = korean(), field = korean(), before = Seen(field.host)
        try #require(before.preedit.hasSuffix("한") && before.draft == "~translate " && before.panel != nil, "the premise: \(before)")
        let expected = try #require(await usual.runs())
        leaving.leave(field, "한")
        field.host.focus()
        #expect(field.host.composer.draft == "~translate 한" && field.host.document.isEmpty, "\(Seen(field.host)); before: \(before)")
        #expect(field.host.preedit == before.preedit && field.host.panel != nil, "\(Seen(field.host)); before: \(before)")
        let sent = await field.runs()
        #expect(sent == expected, "\(sent ?? "nothing asked"); expected \(expected)")
    }

    static func expectGoesInOnceTheFieldIsLeft(_ field: Field, _ key: SystemKey, _ text: String, _ note: String) {
        let before = Seen(field.host), accent = field.host.composer.pendingAccent
        #expect(field.press(key, repeats: 2) == [false, false, false], "\(note): taken")
        field.letGo(key.modifiers)
        expectNothingChanged(field, before, note)
        #expect(field.host.composer.pendingAccent == accent, "\(note): \(field.host.composer.pendingAccent ?? "no accent")")
        field.host.send(.blur)
        #expect(field.host.document == text && field.host.panel == nil, "\(note), away: \(field.host.document.debugDescription)")
        field.host.focus()
        #expect(field.host.document == text && field.host.panel == nil && !field.host.composer.isComposing, "\(note), back: \(field.host.document.debugDescription)")
    }

    @Test(arguments: SystemKey.all)
    func theDraftOfTranslateModeStaysUntilTheFieldIsLeft(key: SystemKey) throws {
        for (input, target, typed, text) in [(Language.english, OutputLanguage.chinese, "hello wor", "hello wor"), (.chinese, .english, "nihao ", "你好")] {
            let field = Field(input: input)
            field.host.inInterface { _ = field.host.composer.setTranslateMode(TranslateMode.Session(target: target)) }
            field.type(typed)
            try #require(field.host.composer.draft == text && field.host.document.isEmpty && field.host.panel != nil, "the premise: \(Seen(field.host))")
            Self.expectGoesInOnceTheFieldIsLeft(field, key, text, text)
        }
    }

    @Test(arguments: SystemKey.all)
    func anAccentThatWaitsOutsideACommandStaysUntilTheFieldIsLeft(key: SystemKey) throws {
        let field = Field()
        field.host.press(Self.accent)
        try #require(field.host.composer.pendingAccent == "´" && field.host.document.isEmpty, "the premise: \(Seen(field.host))")
        Self.expectGoesInOnceTheFieldIsLeft(field, key, "´", "´")
    }

    @Test(arguments: SystemKey.all, VoiceRig.Pair.all)
    func wordsHeardHandsFreeStayInTheCommand(key: SystemKey, pair: VoiceRig.Pair) throws {
        let rig = VoiceRig()
        rig.improveDraft()
        rig.host.type("hello ")
        rig.tapPair(pair)
        let id = try #require(rig.dictation, "the premise: \(rig.host.platformActions)")
        rig.host.send(.voice(.text("good day", id: id)))
        #expect(!rig.host.press(key.event()))
        let draft = rig.host.composer.draft
        #expect(draft.contains("hello") && draft.contains("good day") && rig.host.panel != nil, "\(draft.debugDescription), \(rig.host.composer.voice)")
        rig.host.send(.blur)
        rig.host.focus()
        #expect(rig.host.composer.draft == draft && rig.host.panel != nil && rig.host.document.isEmpty, "\(Seen(rig.host)); \(rig.host.document.debugDescription)")
    }
}
