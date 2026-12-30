import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum ComposerOrder {
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let shiftReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    static let commandA = KeyEvent(keyCode: 0, characters: "a", modifiers: .command)
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let chordKey = KeyEvent(keyCode: 0x31, characters: " ", charactersIgnoringModifiers: " ", modifiers: .command)
    static let chordRepeat = KeyEvent(keyCode: 0x31, characters: " ", charactersIgnoringModifiers: " ", modifiers: .command,
                                      isRepeat: true)
    static let editor = "com.example.editor"
    static let chrome = "com.google.Chrome"
    static let wechat = "com.tencent.xinWeChat"
    static let passwordManager = "com.1password.1password"

    static func host(app: String = editor, engine: PinyinEngine = FakeEngine(), model: OneAtKeyAloneTests.Model = .init(),
                     adjust: (inout Config) -> Void = { _ in }) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.setOrder([Language.chinese, .english])
        adjust(&config)
        let settled = config
        var services = SessionServices(converter: Converter(loadConfig: { settled }, loadJargon: { _ in [] }, appleModel: model),
                                       loadSettings: { settled })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.voiceSupported = { true }
        services.isVoiceKeyHeld = { true }
        let host = FakeHost(services: services)
        host.app = app
        host.focus()
        return host
    }

    static func typeLetters(_ on: Bool, _ host: FakeHost) {
        host.composer.engine?.setAsciiMode(on)
        host.composer.refreshEngineState()
    }

    static func write(_ line: String, caretBefore end: String, composing word: String, in host: FakeHost, open: KeyEvent = FakeHost.at) {
        typeLetters(true, host)
        host.press(open)
        host.type(line)
        for _ in end { host.press(left) }
        typeLetters(false, host)
        host.type(word)
    }
}

struct ComposerOrderCaretAcceptanceTests {
    typealias Order = ComposerOrder

    enum Way: CaseIterable {
        case pinyin
        case doublePinyin
        case zhuyin

        var letters: String {
            switch self {
            case .pinyin: "wo"
            case .doublePinyin: "nihc"
            case .zhuyin: "5j4"
            }
        }

        var word: String {
            switch self {
            case .pinyin: "我"
            case .doublePinyin: "你好"
            case .zhuyin: "注"
            }
        }

        func host(adjust: (inout Config) -> Void = { _ in }) -> FakeHost {
            let engine: PinyinEngine
            if self == .zhuyin {
                engine = OneAtZhuyinTests.ZhuyinKeysEngine()
            } else {
                let fake = FakeEngine()
                fake.dictionary["nihc"] = ["你好"]
                engine = fake
            }
            let host = ComposerOrder.host(engine: engine, adjust: adjust)
            if self == .doublePinyin { host.composer.pinyinScheme = .xiaohe }
            if self == .zhuyin { host.composer.pinyinScheme = .zhuyin }
            return host
        }
    }

    enum Ending: CaseIterable {
        case escape
        case shiftReturn
        case gear
        case secureInput
        case click
        case inputSource
        case focusLost

        static let puttingLettersIn: [Ending] = [.escape, .shiftReturn, .gear, .secureInput]
        static let leaving: [Ending] = [.click, .inputSource, .focusLost]

        func putsIn(_ way: Way) -> String {
            self == .escape && way == .zhuyin ? way.word : way.letters
        }

        func end(_ host: FakeHost) {
            switch self {
            case .escape: host.press(FakeHost.escape)
            case .shiftReturn: host.press(ComposerOrder.shiftReturn)
            case .gear: host.send(.openSettings)
            case .secureInput:
                host.secure = true
                host.press(KeyEvent(keyCode: 0, characters: "x"))
            case .click: host.send(.pointerDown)
            case .inputSource: host.send(.commit)
            case .focusLost: host.send(.blur)
            }
        }
    }

    private func expectEnded(_ host: FakeHost, _ document: String, _ note: String,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.document == document, "\(note): \(host.document)", sourceLocation: sourceLocation)
        #expect(host.composer.draft.isEmpty && !host.composer.isComposing && !host.composer.engineState.isComposing, "\(note)",
                sourceLocation: sourceLocation)
    }

    private func expectPutIn(_ ending: Ending, line: String, caretBefore end: String, letters: String, _ expected: String,
                             _ host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) throws {
        Order.write(line, caretBefore: end, composing: letters, in: host)
        try #require(host.composer.engineState.isComposing && host.composer.draft == "@" + line, "\(host.composer.draft)",
                     sourceLocation: sourceLocation)
        ending.end(host)
        expectEnded(host, expected, "\(ending), \(letters)", sourceLocation: sourceLocation)
        #expect(host.settingsOpened.count == (ending == .gear ? 1 : 0), "\(ending)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Ending.puttingLettersIn, Way.allCases)
    func theLettersGoInAtTheCaret(_ ending: Ending, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            try expectPutIn(ending, line: "ask me later", caretBefore: "later", letters: way.letters,
                            "@ask me \(ending.putsIn(way))later", way.host())
        }
    }

    @Test(arguments: [Ending.click, .inputSource], Way.allCases)
    func aClickOrTheInputSourceDropsTheLettersAndPutsTheRestOfTheDraftIn(_ ending: Ending, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            try expectPutIn(ending, line: "ask me later", caretBefore: "later", letters: way.letters,
                            "@ask me later", way.host())
        }
    }

    @Test(arguments: Ending.leaving, Way.allCases)
    func leavingAOneLineNoteDropsTheLettersAndPutsTheRestOfItIn(_ ending: Ending, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            try expectPutIn(ending, line: "note buy milk", caretBefore: "milk", letters: way.letters,
                            "@note buy milk", way.host())
        }
    }

    @Test(arguments: Way.allCases)
    func theLettersOfAOneLineNoteGoInAtTheCaretWhenSecureInputStarts(_ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            try expectPutIn(.secureInput, line: "note buy milk", caretBefore: "milk", letters: way.letters,
                            "@note buy \(way.letters)milk", way.host())
        }
    }

    @Test(arguments: Way.allCases)
    func aSentenceKeptOnLosingTheFocusStillHasItsCaret(_ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            let host = way.host()
            Order.write("ask me later", caretBefore: "later", composing: way.letters, in: host)
            host.send(.blur)
            #expect(host.document.isEmpty && host.session.keepsDraft, "\(host.document)")
            #expect(host.composer.textAsTyped == "@ask me \(way.letters)later", "\(host.composer.textAsTyped)")
            host.focus()
            host.press(FakeHost.escape)
            expectEnded(host, "@ask me \(Ending.escape.putsIn(way))later", "back in the field")
        }
    }

    @Test(arguments: Ending.puttingLettersIn, Way.allCases)
    func withTheCaretAtTheEndTheLettersFollowTheLine(_ ending: Ending, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            try expectPutIn(ending, line: "ask me later", caretBefore: "", letters: way.letters,
                            "@ask me later\(ending.putsIn(way))", way.host())
        }
    }

    @Test(arguments: Way.allCases, ["later", "ask me later", "k me later", ""])
    func theTextAsTypedAndThePanelHaveTheLettersAtTheCaret(_ way: Way, _ end: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = way.host(), line = "ask me later"
            Order.write(line, caretBefore: end, composing: way.letters, in: host)
            let before = String(line.dropLast(end.count)) + way.letters
            #expect(host.composer.textAsTyped == "@" + before + end, "\(host.composer.textAsTyped)")
            #expect(String(host.preedit.dropFirst()) == before + end, "\(host.preedit)")
            #expect(host.panel?.input?.caret == before.count + 1, "\(String(describing: host.panel?.input?.caret))")
        }
    }

    static let places: [(line: String, end: String)] = [
        ("hello there", "hello there"), ("hello there", "llo there"), ("translate", "late"), ("say 👨‍👩‍👧 now", " now"),
        ("say 👨‍👩‍👧 now", "👨‍👩‍👧 now"), ("say 🇨🇳🇯🇵 now", "🇯🇵 now"), ("cafe\u{301} now", " now"), ("cafe\u{301} now", "e\u{301} now"),
        ("later later", "later"), ("later later", "later later"),
    ]

    @Test(arguments: places, [Ending.escape, .shiftReturn, .secureInput])
    func theLettersGoInWhereverTheCaretIs(_ place: (line: String, end: String), _ ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            try expectPutIn(ending, line: place.line, caretBefore: place.end, letters: "wo",
                            "@" + place.line.dropLast(place.end.count) + "wo" + place.end, Way.pinyin.host())
        }
    }

    @Test(arguments: [Ending.escape, .shiftReturn, .secureInput])
    func theLettersGoInAtTheCaretOfAPastedLine(_ ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let host = Way.pinyin.host()
            host.clipboard = .text("ask 他们 later")
            host.press(FakeHost.at)
            host.press(FakeHost.controlV)
            try #require(host.composer.draft == "@ask 他们 later", "\(host.composer.draft)")
            for _ in "later" { host.press(Order.left) }
            host.type("wo")
            #expect(host.composer.textAsTyped == "@ask 他们 wolater", "\(host.composer.textAsTyped)")
            ending.end(host)
            expectEnded(host, "@ask 他们 wolater", "\(ending)")
        }
    }

    @Test(arguments: Ending.puttingLettersIn)
    func aDraftOpenedByTheCombinationGoesInWithoutTheCharacter(_ ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let host = Way.pinyin.host { $0.magicChord = Order.chord }
            Order.write("ask me later", caretBefore: "later", composing: "wo", in: host, open: Order.chordKey)
            ending.end(host)
            expectEnded(host, "ask me wolater", "\(ending)")
        }
    }

    @Test(arguments: Way.allCases)
    func theConvertedWordGoesInAtTheCaret(_ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for (end, expected) in [("later", "@ask me \(way.word)later"), ("", "@ask me later\(way.word)")] {
                let direct = way.host()
                Order.write("ask me later", caretBefore: end, composing: way.letters, in: direct)
                #expect(commits(direct.composer.commitAll(convertingComposition: true)) == [expected])
                #expect(direct.composer.draft.isEmpty && !direct.composer.isComposing)

                let shortcut = way.host()
                Order.write("ask me later", caretBefore: end, composing: way.letters, in: shortcut)
                #expect(!shortcut.press(Order.commandA), "the app gets the shortcut")
                expectEnded(shortcut, expected, "⌘A")
            }
        }
    }

    @Test(arguments: Way.allCases)
    func shiftPutsTheWordIntoTheLineAtTheCaret(_ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            let host = way.host()
            Order.write("ask me later", caretBefore: "later", composing: way.letters, in: host)
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1))
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 1.1))
            #expect(host.document.isEmpty && !host.composer.engineState.isComposing)
            #expect(["@ask me \(way.letters)later", "@ask me \(way.word)later"].contains(host.composer.draft), "\(host.composer.draft)")
        }
    }

    static func hostWithAPendingAccentAtTheCaret() throws -> FakeHost {
        let host = Way.pinyin.host()
        Order.write("ask me later", caretBefore: "later", composing: "", in: host)
        Order.typeLetters(true, host)
        var accent = KeyEvent(keyCode: 0x0E, characters: "´")
        accent.isDeadKey = true
        host.press(accent)
        try #require(host.composer.pendingAccent == "´")
        #expect(host.composer.textAsTyped == "@ask me ´later", "\(host.composer.textAsTyped)")
        #expect(String(host.preedit.dropFirst()) == "ask me ´later", "\(host.preedit)")
        return host
    }

    @Test(arguments: [Ending.shiftReturn, .secureInput, .click, .inputSource])
    func aPendingAccentGoesInAtTheCaret(_ ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.hostWithAPendingAccentAtTheCaret()
            ending.end(host)
            expectEnded(host, "@ask me ´later", "\(ending)")
        }
    }

    @Test func aPendingAccentStaysInTheDraftAtTheCaretWhenTheFocusIsLost() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.hostWithAPendingAccentAtTheCaret()
            Ending.focusLost.end(host)
            #expect(host.document.isEmpty && host.panel == nil, "the field holds \(host.document.debugDescription)")
            host.focus()
            #expect(host.composer.draft == "@ask me ´later" && host.composer.cursorTailCount == "later".count, "\(host.composer.draft)")
            #expect(host.document.isEmpty && host.composer.pendingAccent == nil && host.panel != nil, "the field holds \(host.document.debugDescription)")
        }
    }

    @Test(arguments: [Ending.secureInput, .click, .inputSource, .focusLost])
    func hangulGoesInAtTheCaretOfANote(_ ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let host = Way.pinyin.host()
            Order.write("note buy milk", caretBefore: "milk", composing: "", in: host)
            host.composer.hangulTables = PackData.hangul
            host.composer.inputLanguages = [.english, .korean]
            Order.typeLetters(true, host)
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1))
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 1.1))
            try #require(host.composer.inputLanguage == .korean)
            for (code, letter) in [(UInt16(0x05), "g"), (0x28, "k"), (0x01, "s")] {
                host.press(KeyEvent(keyCode: code, characters: letter))
            }
            try #require(host.composer.hangul.preedit == "한", "\(host.composer.hangul.preedit)")
            #expect(host.composer.textAsTyped == "@note buy 한milk", "\(host.composer.textAsTyped)")
            #expect(host.preedit.hasSuffix("buy 한milk"), "\(host.preedit)")
            ending.end(host)
            expectEnded(host, "@note buy 한milk", "\(ending)")
        }
    }

    private func noteWithLines(_ host: FakeHost) throws {
        Order.write("note ", caretBefore: "", composing: "", in: host)
        host.clipboard = .text("buy milk\nbuy eggs")
        host.press(FakeHost.controlV)
        try #require(host.composer.draft == "@note buy milk\nbuy eggs", "\(host.composer.draft)")
    }

    @Test(arguments: Ending.leaving + [.secureInput], [0, 4])
    func aNoteWithSeveralLinesIsCopiedNotPutIn(_ ending: Ending, _ back: Int) async throws {
        try await withInterfaceLanguage("en") {
            let host = Way.pinyin.host()
            try noteWithLines(host)
            for _ in 0..<back { host.press(Order.left) }
            ending.end(host)
            expectEnded(host, "", "\(ending)")
            #expect(host.copied == ["buy milk\nbuy eggs"], "\(host.copied)")
        }
    }

    @Test func aNoteWithSeveralLinesKeepsTheLettersAtItsEndWhenSecureInputStarts() async throws {
        try await withInterfaceLanguage("en") {
            let host = Way.pinyin.host()
            try noteWithLines(host)
            Order.typeLetters(false, host)
            host.type("wo")
            Ending.secureInput.end(host)
            expectEnded(host, "", "several lines")
            #expect(host.copied == ["buy milk\nbuy eggswo"], "\(host.copied)")
        }
    }

    @Test(arguments: ["later", ""])
    func aSpokenTextIsPutInAtTheEnd(_ end: String) async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await withInterfaceLanguage("en") {
                let host = ComposerOrder.host { $0.voiceInput = true }
                Order.write("ask me later", caretBefore: end, composing: "", in: host)
                host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: 100))
                host.fireTimers()
                guard case let .startVoice(id, _)? = host.platformActions.last else {
                    Issue.record("no dictation: \(host.platformActions)")
                    return
                }
                host.send(.voice(.text("please", id: id)))
                host.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: 101))
                try #require(host.composer.voice == .finishing(id: id, text: "please"))
                host.send(.pointerDown)
                expectEnded(host, "@ask me later please", "caret before \(end)")
            }
        }
    }
}

struct ComposerOrderHeldChordAcceptanceTests {
    typealias Order = ComposerOrder

    enum Presses: CaseIterable {
        case repeats
        case secondPress
        case both

        func press(_ host: FakeHost) {
            if self != .secondPress { for _ in 0..<5 { host.press(ComposerOrder.chordRepeat) } }
            if self != .repeats { host.press(ComposerOrder.chordKey) }
        }
    }

    enum Waiting: CaseIterable {
        case returnKey
        case tab
        case row
        case gear

        func start(_ host: FakeHost) {
            switch self {
            case .returnKey: host.press(FakeHost.enter)
            case .tab: host.press(FakeHost.tab)
            case .row: host.send(.pick(0))
            case .gear: host.send(.openSettings)
            }
        }
    }

    struct Seen: Equatable {
        var document: String
        var draft: String
        var selection: String?
        var phase: Composer.Phase
        var settings: Int
        var panel: [String]
        var requests: Int
        var sentTheSelection: Bool
    }

    private func reading(_ model: OneAtKeyAloneTests.Model, selected: Bool, toldRange: Range<Int>? = nil,
                         actionKey: ActionKey = .enter) throws -> FakeHost {
        let host = Order.host(model: model) {
            $0.magicChord = Order.chord
            $0.actionKey = actionKey
        }
        host.document = "hello there"
        host.caretOffset = 0
        host.selection = selected ? 0..<5 : nil
        host.selectionReadsWait = true
        var told = host.context
        (told.selection, told.selectionFollows) = (nil, true)
        if let toldRange { told.selectedRange = toldRange }
        host.press(Order.chordKey, with: told)
        try #require(host.composer.selectionPending && host.selectionReads.count == 1)
        Order.typeLetters(true, host)
        return host
    }

    private static func rows(_ host: FakeHost) -> [PanelModel.Row]? {
        host.panel.map { ProcessWideNames.leftOut(of: $0).rows }
    }

    private func seen(_ host: FakeHost, _ model: OneAtKeyAloneTests.Model, expectsRequest: Bool) -> Seen {
        if expectsRequest {
            #expect(host.settle { !model.requests.isEmpty && host.composer.phase == .choosing }, "\(host.composer.phase)")
        } else {
            host.settle(timeout: 0.1) { false }
            #expect(host.settle { if case .translating = host.composer.phase { false } else { true } }, "\(host.composer.phase)")
        }
        return Seen(document: host.document, draft: host.composer.draft, selection: host.composer.selection?.text,
                    phase: host.composer.phase, settings: host.settingsOpened.count, panel: host.panel?.rows.map(\.text) ?? [],
                    requests: model.requests.count,
                    sentTheSelection: model.requests.contains { YourNameAcceptanceTests.texts($0).contains { $0.contains("hello") } })
    }

    @Test(arguments: Presses.allCases, [true, false])
    func pressesOfTheCombinationLeaveTheReadOpen(_ presses: Presses, _ selected: Bool) async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["", "tr"] {
                let model = OneAtKeyAloneTests.Model(), host = try reading(model, selected: selected)
                host.type(typed)
                let (draft, rows, outputs) = (host.composer.draft, Self.rows(host), host.outputs.count)
                presses.press(host)
                #expect(host.composer.selectionPending && host.composer.parkedForSelection == nil, "\(typed)")
                #expect(host.composer.draft == draft && Self.rows(host) == rows && host.document == "hello there", "\(typed)")
                #expect(host.selectionReads.count == 1 && host.outputs[outputs...].allSatisfy { $0 != .openSettings(nil) }, "\(typed)")
                host.answerFieldReads()
                #expect(!host.composer.selectionPending && host.composer.selection?.text == (selected ? "hello" : nil),
                        "\(typed): \(host.composer.selection?.text ?? "none")")
                #expect(host.composer.draft == draft && host.document == "hello there", "\(typed)")
            }
        }
    }

    @Test(arguments: Waiting.allCases, Presses.allCases)
    func whatWaitsRunsWhenTheReadLands(_ waiting: Waiting, _ presses: Presses) async throws {
        try await withInterfaceLanguage("en") {
            for selected in [true, false] {
                let sentence = "improvetherest"
                func run(held: Bool) throws -> Seen {
                    let model = OneAtKeyAloneTests.Model()
                    let host = try reading(model, selected: selected, toldRange: waiting == .gear ? 0..<0 : nil)
                    if held { presses.press(host) }
                    host.type(sentence)
                    waiting.start(host)
                    let parked = host.composer.parkedForSelection
                    try #require(parked != nil)
                    if held {
                        presses.press(host)
                        #expect(host.composer.selectionPending && host.composer.parkedForSelection == parked, "\(selected)")
                        #expect(host.settingsOpened.isEmpty && model.requests.isEmpty && host.document == "hello there", "\(selected)")
                    }
                    host.answerFieldReads()
                    return seen(host, model, expectsRequest: waiting != .gear)
                }
                let (alone, held) = (try run(held: false), try run(held: true))
                #expect(held == alone, "\(selected): \(held), alone \(alone)")
                switch waiting {
                case .returnKey, .row: #expect(alone.requests == 1 && alone.sentTheSelection == selected, "\(selected): \(alone)")
                case .tab: #expect(alone.draft != "@" + sentence && !alone.draft.isEmpty, "\(selected): \(alone)")
                case .gear:
                    #expect(alone.settings == 1 && alone.document == (selected ? "" : sentence) + "hello there", "\(selected): \(alone)")
                }
            }
        }
    }

    @Test(arguments: [true, false])
    func theActionKeysCombinationStillWaitsAndRuns(_ selected: Bool) async throws {
        try await withInterfaceLanguage("en") {
            func run(_ key: KeyEvent, _ action: ActionKey) throws -> Seen {
                let model = OneAtKeyAloneTests.Model(), host = try reading(model, selected: selected, actionKey: action)
                host.type("improvetherest")
                host.press(key)
                #expect(host.composer.selectionPending && host.composer.parkedForSelection == .key(key), "\(key.keyCode)")
                host.answerFieldReads()
                return seen(host, model, expectsRequest: true)
            }
            let (combination, enter) = (try run(Order.chordKey, .shortcut(Order.chord)), try run(FakeHost.enter, .enter))
            #expect(enter.requests == 1 && enter.sentTheSelection == selected && combination == enter, "\(combination), Return \(enter)")
        }
    }
}

struct ComposerOrderFieldWantsAcceptanceTests {
    typealias Order = ComposerOrder
    typealias Parts = FieldContext.Parts

    enum Told: CaseIterable {
        case noPasswordField
        case passwordField
        case unknown
    }

    enum MagicKey: CaseIterable {
        case combination
        case character

        var event: KeyEvent { self == .combination ? ComposerOrder.chordKey : FakeHost.at }
        func asTyped(_ sentence: String) -> String { self == .combination ? sentence : "@" + sentence }
    }

    static let sentence = "write a polite answer"

    private func host(_ app: String, _ told: Told, _ magicKey: MagicKey, useSelection: Bool = true, terminal: Bool = false,
                      selected: Bool = false) -> FakeHost {
        let host = Order.host(app: app) {
            $0.magicChord = magicKey == .combination ? Order.chord : nil
            $0.useSelection = useSelection
        }
        host.terminal = terminal
        host.passwordField = told == .passwordField
        host.cannotTellPasswordField = told == .unknown
        host.readsWhatIsWanted = true
        host.focus()
        host.press(FakeHost.right, with: FieldContext(read: .secure))
        host.document = "\nhello there"
        host.caretOffset = 0
        host.selection = selected ? 1..<6 : nil
        return host
    }

    private func wants(_ host: FakeHost, _ magicKey: MagicKey) -> Parts {
        host.session.fieldWants(for: magicKey.event, given: FieldContext(read: .secure))
    }

    @Test(arguments: [(Order.editor, Told.noPasswordField), (Order.chrome, .noPasswordField), (Order.chrome, .unknown),
                      (Order.wechat, .unknown)], [true, false])
    func theCombinationAsksForTheSelectedRange(_ field: (app: String, told: Told), _ useSelection: Bool) async {
        await withInterfaceLanguage("en") {
            let host = host(field.app, field.told, .combination, useSelection: useSelection)
            let told = wants(host, .combination)
            #expect(told.contains(.selectedRange) && !told.contains(.beforeCaret), "\(told)")
            #expect(told.contains(.selection) == (useSelection && !(field.app == Order.chrome && field.told == .unknown)), "\(told)")
            #expect(host.context(wantedFor: Order.chordKey).read.contains(.selectedRange))
        }
    }

    @Test(arguments: MagicKey.allCases, [true, false])
    func theRangeIsNeverAskedForWhereItMayNotBeRead(_ magicKey: MagicKey, _ useSelection: Bool) async {
        await withInterfaceLanguage("en") {
            var hosts = [Order.editor, Order.chrome, Order.wechat, Order.passwordManager].map {
                ($0 + ", a password field", host($0, .passwordField, magicKey, useSelection: useSelection))
            }
            hosts += Told.allCases.map { ("password manager, \($0)", host(Order.passwordManager, $0, magicKey, useSelection: useSelection)) }
            hosts += Told.allCases.map { ("terminal, \($0)", host(Order.editor, $0, magicKey, useSelection: useSelection, terminal: true)) }
            hosts.append(("another app, unknown", host(Order.editor, .unknown, magicKey, useSelection: useSelection)))
            for (name, host) in hosts {
                let read = host.context(wantedFor: magicKey.event).read
                #expect(read.isDisjoint(with: [.selectedRange, .selection]), "\(name): \(read)")
            }
            let secure = host(Order.editor, .noPasswordField, magicKey, useSelection: useSelection)
            #expect(secure.session.fieldWants(for: magicKey.event, given: FieldContext(read: .secure, secure: true)) == .secure)
        }
    }

    static let characterWants: [(app: String, told: Told, use: Bool, first: Parts, all: Parts)] = [
        (Order.editor, .noPasswordField, true, [.secure, .beforeCaret, .selectedRange], [.secure, .beforeCaret, .selectedRange, .selection]),
        (Order.editor, .noPasswordField, false, [.secure, .beforeCaret, .selectedRange], [.secure, .beforeCaret, .selectedRange]),
        (Order.editor, .unknown, true, [.secure, .beforeCaret], [.secure, .beforeCaret]),
        (Order.editor, .passwordField, true, [.secure, .beforeCaret], [.secure, .beforeCaret]),
        (Order.chrome, .noPasswordField, true, [.secure, .beforeCaret, .selectedRange], [.secure, .beforeCaret, .selectedRange, .selection]),
        (Order.chrome, .unknown, true, [.secure, .beforeCaret, .selectedRange], [.secure, .beforeCaret, .selectedRange]),
        (Order.chrome, .unknown, false, [.secure, .beforeCaret, .selectedRange], [.secure, .beforeCaret, .selectedRange]),
        (Order.chrome, .passwordField, true, [.secure, .beforeCaret], [.secure, .beforeCaret]),
        (Order.passwordManager, .noPasswordField, true, [.secure, .passwordField], [.secure, .passwordField]),
    ]

    @Test func theCharacterAsksForWhatItAskedForBefore() async {
        await withInterfaceLanguage("en") {
            for row in Self.characterWants {
                let host = host(row.app, row.told, .character, useSelection: row.use), note = "\(row.app), \(row.told), \(row.use)"
                let first = wants(host, .character), all = host.context(wantedFor: FakeHost.at).read
                #expect(first == row.first, "\(note): first \(first)")
                #expect(all == row.all, "\(note): all \(all)")
            }
        }
    }

    private func clickGear(_ host: FakeHost, _ magicKey: MagicKey) throws {
        host.press(magicKey.event)
        try #require(host.composer.oneAt != nil && !host.composer.selectionPending)
        Order.typeLetters(true, host)
        host.type(Self.sentence)
        try #require(host.panel?.showsSettings == true)
        host.send(.openSettings)
        #expect(host.settingsOpened.count == 1 && host.composer.draft.isEmpty)
    }

    @Test(arguments: [(Order.editor, Told.noPasswordField), (Order.chrome, .noPasswordField), (Order.chrome, .unknown)], MagicKey.allCases)
    func withTheSelectedTextOffTheGearLeavesTheSentence(_ field: (app: String, told: Told), _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let host = host(field.app, field.told, magicKey, useSelection: false)
            try clickGear(host, magicKey)
            #expect(host.document == magicKey.asTyped(Self.sentence) + "\nhello there", "\(host.document)")
        }
    }

    @Test(arguments: [(Order.editor, Told.noPasswordField), (Order.chrome, .noPasswordField), (Order.chrome, .unknown)], MagicKey.allCases)
    func withTheSelectedTextOffTheGearPutsNothingInOverASelection(_ field: (app: String, told: Told), _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let host = host(field.app, field.told, magicKey, useSelection: false, selected: true)
            try clickGear(host, magicKey)
            #expect(host.document == "\nhello there" && host.selection == 1..<6, "\(host.document)")
        }
    }

    @Test(arguments: MagicKey.allCases)
    func anUntoldBrowserReadsANonEmptyRangeAfterTheKey(_ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let host = host(Order.chrome, .unknown, magicKey, selected: true)
            host.selectionReadsWait = true
            host.press(magicKey.event)
            #expect(host.selectionReads.count == 1 && host.composer.selectionPending, "\(host.selectionReads)")
            host.answerFieldReads()
            #expect(host.composer.selection?.text == "hello", "\(host.composer.selection?.text ?? "none")")
            #expect(host.document == "\nhello there")
        }
    }

    @Test(arguments: MagicKey.allCases)
    func anUntoldBrowserWithAnEmptyRangeLeavesTheSentenceOnTheGear(_ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let host = host(Order.chrome, .unknown, magicKey)
            try clickGear(host, magicKey)
            #expect(host.selectionReads.isEmpty)
            #expect(host.document == magicKey.asTyped(Self.sentence) + "\nhello there", "\(host.document)")
        }
    }
}
