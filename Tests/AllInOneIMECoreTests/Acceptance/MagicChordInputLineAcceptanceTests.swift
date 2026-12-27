import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordInputLineAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests
    typealias Base = TriggerPunctuationAcceptanceTests
    typealias Input = PanelModel.Input
    typealias Desk = OneMagicKeyAcceptanceTests.Desk

    static let characters = ["~", "@", "#"]
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let commandSpaceKey = KeyEvent(keyCode: 0x31, characters: " ", charactersIgnoringModifiers: " ", modifiers: .command)
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let shiftReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    static let paste = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)
    static let onlyTheCaret = Input(text: "", caret: 0)

    static func wide(_ character: String) -> String {
        character.unicodeScalars.first.flatMap { UnicodeScalar($0.value + 0xFEE0) }.map(String.init) ?? character
    }

    static func opened(trigger: String = "~", input: Language = .english, typing text: String = "",
                       adjust: (inout Config) -> Void = { _ in }) -> FakeHost {
        let host = Chord.host(trigger: trigger, input: input, adjust: adjust)
        #expect(host.press(Chord.chordKey), "the premise: the combination opens the list")
        host.type(text)
        return host
    }

    static func byCharacter(_ trigger: String, typing text: String = "") -> FakeHost {
        let host = Chord.host(trigger: trigger, chord: nil)
        host.press(Base.key(trigger))
        host.type(text)
        return host
    }

    static func expectLine(_ text: String, caret: Int? = nil, _ host: FakeHost, _ step: String,
                           sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.panel?.input == Input(text: text, caret: caret ?? text.count),
                "\(step): \(String(describing: host.panel?.input)), draft \(host.composer.draft.debugDescription)", sourceLocation: sourceLocation)
    }

    static func expectNoCharacter(_ trigger: String, _ host: FakeHost, _ step: String,
                                  sourceLocation: SourceLocation = #_sourceLocation) {
        let line = host.panel?.inputLine
        #expect(line != nil && line?.contains(trigger) == false && line?.contains(wide(trigger)) == false,
                "\(step): \(String(describing: line)), draft \(host.composer.draft.debugDescription)", sourceLocation: sourceLocation)
    }

    @Test(arguments: characters)
    func theLineOfAnEmptyFieldHasOnlyTheCaret(trigger: String) async {
        await Chord.inEnglish {
            let host = Chord.host(trigger: trigger)
            #expect(host.panel?.input == nil, "nothing is opened: no line")
            #expect(host.press(Chord.chordKey))
            Self.expectLine("", caret: 0, host, "opened")
            #expect(host.panel?.inputLine == "▏", "\(String(describing: host.panel?.inputLine))")
            #expect(host.composer.draft == trigger, "the draft inside stays: \(host.composer.draft)")
            #expect(host.document.isEmpty)
            let rows = host.panel?.rows.map(\.text) ?? []
            #expect(!rows.isEmpty && rows == Self.byCharacter(trigger).panel?.rows.map(\.text), "the same rows as by the character: \(rows)")
        }
    }

    @Test func commandSpaceShowsOnlyTheCaretToo() async {
        await Chord.inEnglish {
            let host = Chord.host(chord: Self.commandSpace)
            #expect(host.press(Self.commandSpaceKey))
            Self.expectLine("", caret: 0, host, "⌘Space")
            host.type("tr")
            Self.expectLine("tr", host, "⌘Space, tr")
        }
    }

    @Test func rightAfterAWordAndWithSelectedTextTheLineHasOnlyTheCaret() async {
        await Chord.inEnglish {
            let word = Chord.host()
            word.type("ab")
            word.press(Chord.chordKey)
            Self.expectLine("", caret: 0, word, "after a word")
            #expect(word.document == "ab" && word.panel?.rows.isEmpty == false)

            let selected = Chord.host()
            selected.readsWhatIsWanted = true
            selected.document = "hello world"
            selected.selection = 6..<11
            selected.press(Chord.chordKey)
            Self.expectLine("", caret: 0, selected, "with a selection")
            #expect(selected.composer.selection?.text == "world" && selected.panel?.rows.isEmpty == false)
            #expect(selected.panel?.header.contains { $0.contains("world") } == true, "\(selected.panel?.header ?? [])")
            #expect(selected.document == "hello world")
        }
    }

    @Test func afterEscapeAndAfterTheLastLetterIsDeletedThereIsNoStaleLine() async {
        await Chord.inEnglish {
            let host = Self.opened(typing: "t")
            host.press(backspaceKey)
            Self.expectLine("", caret: 0, host, "the letter deleted: the caret alone again")
            host.press(FakeHost.escape)
            #expect(host.panel?.input == nil && Chord.idle(host) && host.document.isEmpty, "\(String(describing: host.panel?.input))")
            #expect(SessionText.panelInput(host.composer) == nil)

            let emptied = Self.opened()
            emptied.press(backspaceKey)
            #expect(emptied.panel?.input == nil && Chord.idle(emptied), "backspace closes it: \(String(describing: emptied.panel?.input))")
        }
    }

    @Test(arguments: characters, ["tr", "summarize this", "xyzq", "3*7+2", "Hello, World"])
    func whatIsTypedIsShownAsItIs(trigger: String, text: String) async {
        await Chord.inEnglish {
            let host = Self.opened(trigger: trigger)
            var typed = ""
            for letter in text {
                host.type(String(letter))
                typed.append(letter)
                Self.expectLine(typed, host, "\(trigger) \(typed)")
            }
            #expect(host.composer.draft == trigger + text && host.document.isEmpty, "\(host.composer.draft)")
        }
    }

    @Test func aPinyinCompositionIsShownWithoutTheCharacter() async {
        await Chord.inEnglish {
            let host = Self.opened(input: .chinese)
            for (letter, shown) in zip("nihao", ["n", "ni", "nih", "niha", "nihao"]) {
                host.type(String(letter))
                #expect(host.panel?.input?.text == shown, "\(String(describing: host.panel?.input))")
                Self.expectNoCharacter("~", host, shown)
            }
            host.press(FakeHost.space)
            Self.expectLine("你好", host, "the word is picked")
            host.type("wo")
            #expect(host.panel?.input?.text == "你好wo", "\(String(describing: host.panel?.input))")
            host.press(FakeHost.space)
            Self.expectLine("你好我", host, "the second word")
            #expect(host.composer.draft == "~你好我")
        }
    }

    @Test func koreanIsShownWithoutTheCharacter() async {
        await Chord.inEnglish {
            let host = Chord.host { $0.setOrder([Language.english, .korean]) }
            host.session.services.hangulTables = { PackData.hangul }
            host.focus()
            host.composer.setInputMode(.korean)
            host.press(Chord.chordKey)
            #expect(host.composer.inputLanguage == .korean, "the premise: Korean input: \(host.composer.inputLanguage)")
            for letter in "gks" { host.press(KoreanAfterTheMagicKeyRig.key(letter)) }
            Self.expectLine("한", host, "letters that begin no command's name are Hangul")
            for left in ["하", "ㅎ", ""] {
                host.press(backspaceKey)
                Self.expectLine(left, host, "a jamo taken back")
            }
            for letter in "improve " { host.press(KoreanAfterTheMagicKeyRig.key(letter)) }
            for (code, letter, shown) in [(UInt16(0x05), "g", "improve › ㅎ"), (0x28, "k", "improve › 하"), (0x01, "s", "improve › 한")] {
                host.press(KeyEvent(keyCode: code, characters: letter))
                Self.expectLine(shown, host, "Korean \(letter)")
            }
        }
    }

    @Test(arguments: ["": "improve › 你好", "xyzq": "xyzq你好"])
    func voiceTextIsShownWithoutTheCharacter(typed: String, shown: String) async throws {
        try await Features.$voiceInputInTests.withValue(true) {
            try await Chord.inEnglish {
                let host = Chord.host { $0.voiceInput = true }
                host.session.services.voiceSupported = { true }
                host.session.services.isVoiceKeyHeld = { true }
                host.focus()
                host.press(Chord.chordKey)
                host.type(typed)
                host.modifiers(ModifierChange(key: .function, modifiers: .function, timestamp: 100))
                host.fireTimers()
                let id = try #require(host.platformActions.compactMap { if case let .startVoice(id, _) = $0 { id } else { nil } }.last,
                                      "the premise: it listens: \(host.platformActions)")
                Self.expectNoCharacter("~", host, "it listens")
                host.send(.voice(.text("你好", id: id)))
                Self.expectLine(shown, host, "heard so far")
                host.modifiers(ModifierChange(key: .function, modifiers: [], timestamp: 101))
                host.send(.voice(.finished("你好", id: id)))
                #expect(host.panel?.input?.text.hasPrefix(shown) == true, "\(String(describing: host.panel?.input))")
                Self.expectNoCharacter("~", host, "all heard")
            }
        }
    }

    @Test func theCaretStandsWhereTheNextLetterGoes() async {
        await Chord.inEnglish {
            let host = Self.opened(typing: "abc")
            host.press(Self.left)
            Self.expectLine("abc", caret: 2, host, "one back")
            host.press(Self.left)
            Self.expectLine("abc", caret: 1, host, "two back")
            host.type("x")
            Self.expectLine("axbc", caret: 2, host, "a letter in the middle")
            for _ in 0..<6 { host.press(Self.left) }
            Self.expectLine("axbc", caret: 0, host, "never before the start")
            host.type("y")
            Self.expectLine("yaxbc", caret: 1, host, "a letter at the start")
            #expect(host.composer.draft == "~yaxbc")
        }
    }

    @Test func theCaretCountsALineBreak() async {
        await Chord.inEnglish {
            let host = Self.opened(typing: "note ")
            host.clipboard = .text("one\nt")
            host.press(Self.paste)
            #expect(host.composer.draft == "~note one\nt", "the premise: a line break is pasted: \(host.composer.draft.debugDescription)")
            host.type("wo")
            let shown = "note › one" + Composer.lineBreak + "two"
            Self.expectLine(shown, host, "after the line break")
            for _ in 0..<4 { host.press(Self.left) }
            Self.expectLine(shown, caret: "note › one".count, host, "back over the line break")
        }
    }

    @Test func shiftReturnPutsInWhatWasTypedWithoutTheCharacter() async {
        await Chord.inEnglish {
            for text in ["xyzq", "5~10"] {
                let host = Self.opened(typing: text)
                host.press(Self.shiftReturn)
                #expect(host.document == text && host.panel?.input == nil && Chord.idle(host), "\(host.document.debugDescription)")
            }
        }
    }

    @Test(arguments: characters)
    func aPickedCommandReadsAsBefore(trigger: String) async {
        await Chord.inEnglish {
            for name in ["improve", "translate"] {
                let host = Self.opened(trigger: trigger, typing: name)
                host.press(FakeHost.tab)
                Self.expectLine("\(name) › ", host, "Tab on \(name)")
                host.type("hello")
                Self.expectLine("\(name) › hello", host, "\(name) hello")
                let character = Self.byCharacter(trigger, typing: name)
                character.press(FakeHost.tab)
                character.type("hello")
                #expect(host.panel?.input == character.panel?.input, "as by the character: \(String(describing: character.panel?.input))")
            }
        }
    }

    @Test(arguments: characters)
    func theStoredCharacterTypedLaterIsAPlainCharacter(trigger: String) async {
        await Chord.inEnglish {
            let text = "5\(trigger)10"
            let list = Self.opened(trigger: trigger, typing: text)
            Self.expectLine(text, list, "in the list")
            list.press(FakeHost.escape)
            #expect(list.document == text && Chord.idle(list), "Escape: \(list.document.debugDescription)")

            let command = Self.opened(trigger: trigger, typing: "improve \(text)")
            Self.expectLine("improve › \(text)", command, "in a command's text")
            command.press(Self.left)
            Self.expectLine("improve › \(text)", caret: "improve › \(text)".count - 1, command, "the caret one back")

            let spaced = Self.opened(trigger: trigger, typing: "improve a \(trigger) b")
            Self.expectLine("improve › a \(trigger) b", spaced, "alone between spaces")
        }
    }

    @Test(arguments: characters)
    func theStoredCharacterBeforeACommandsNameInTheTextIsAPlainCharacter(trigger: String) async {
        await Chord.inEnglish {
            let text = "ask \(trigger)improve now"
            let command = Self.opened(trigger: trigger, typing: "translate \(text)")
            #expect(command.composer.draft == "\(trigger)translate \(text)", "the premise: \(command.composer.draft)")
            Self.expectLine("translate › \(text)", command, "a name after the character in a command's text")
            let list = Self.opened(trigger: trigger, typing: text)
            Self.expectLine(text, list, "a name after the character in the list")
        }
    }

    @Test(arguments: characters)
    func theStoredCharacterBeforeTheUsersOwnCommandInTheTextIsAPlainCharacter(trigger: String) async {
        await Chord.inEnglish {
            let host = Self.opened(trigger: trigger) { $0.customCommands = MagicChordNamesAcceptanceTests.own }
            host.type("translate a \(trigger)py")
            Self.expectLine("translate › a \(trigger)py", host, "the user's own command after the character")
        }
    }

    @Test(arguments: characters)
    func theStoredCharacterIsPlainInTheTranslateMode(trigger: String) {
        let composer = MagicChordReplacesCharacterTranslateModeAcceptanceTests.englishComposer(byCharacter: false)
        composer.commandTrigger = trigger
        for text in ["5\(trigger)10", "\(trigger)hi"] {
            MagicChordReplacesCharacterTranslateModeAcceptanceTests.type(text, composer)
            #expect(composer.inModeComposition && SessionText.panelInput(composer) == Input(text: text, caret: text.count),
                    "\(String(describing: SessionText.panelInput(composer)))")
            _ = composer.handleKeyDown(escKey)
            _ = composer.appTookMarkedText()
        }
    }

    @Test(arguments: characters)
    func withTheCharacterNothingChanges(trigger: String) async {
        await Chord.inEnglish {
            let wide = Self.wide(trigger)
            Self.expectLine(trigger, Self.byCharacter(trigger), "alone")
            Self.expectLine("tr", Self.byCharacter(trigger, typing: "tr"), "a command's name")
            Self.expectLine("\(wide)xyzq", Self.byCharacter(trigger, typing: "xyzq"), "no command's name")
            Self.expectLine("\(wide)5\(wide)10", Self.byCharacter(trigger, typing: "5\(trigger)10"), "a second one in the list")
            Self.expectLine("improve › 5\(wide)10", Self.byCharacter(trigger, typing: "improve 5\(trigger)10"), "a second one in a text")
            let escaped = Self.byCharacter(trigger, typing: "xyzq")
            escaped.press(FakeHost.escape)
            #expect(escaped.document == trigger + "xyzq", "\(escaped.document)")
        }
    }

    @Test func eachMagicKeyShowsItsOwnLineAfterAChangeInTheSettings() async {
        await Chord.inEnglish {
            let desk = Desk(OneMagicKeyAcceptanceTests.config())
            func shows(_ line: String, _ key: KeyEvent, _ typed: String, _ step: String) {
                desk.host.press(key)
                Self.expectLine(line, desk.host, step)
                desk.host.type("xyzq")
                Self.expectLine(typed, desk.host, "\(step), typed")
                desk.host.press(FakeHost.escape)
                desk.host.document = ""
                #expect(desk.host.panel?.input == nil, "\(step): closed")
            }
            shows("~", Base.key("~"), "～xyzq", "the character")
            desk.change { $0.magicChord = Chord.chord }
            shows("", Chord.chordKey, "xyzq", "the combination")
            desk.change { $0.chooseCommandTrigger("#") }
            shows("#", Base.key("#"), "＃xyzq", "another character")
            desk.change { $0.magicChord = Self.commandSpace }
            shows("", Self.commandSpaceKey, "xyzq", "another combination")
            desk.change { $0.magicChord = nil }
            shows("#", Base.key("#"), "＃xyzq", "the character again")
        }
    }
}
