import Foundation
import Testing
@testable import AllInOneIMECore

struct InputLanguageTests {
    static let codes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    func key(_ letter: Character, shift: Bool = false) -> KeyEvent {
        let text = shift ? letter.uppercased() : String(letter)
        return KeyEvent(keyCode: Self.codes[letter]!, characters: text, charactersIgnoringModifiers: String(letter),
                        modifiers: shift ? .shift : [])
    }

    func type(_ letters: String, _ c: Composer) -> [Composer.Effect] {
        letters.flatMap { c.handleKeyDown(key($0)).effects }
    }

    func korean() -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.hangulTables = PackData.hangul
        c.inputLanguages = [.english, .korean]
        c.setInputMode(.korean)
        return c
    }

    func shiftTap(_ c: Composer, at t: Double) -> [Composer.Effect] {
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: t)
        return c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: t + 0.1)
    }

    @Test func koreanComposesSyllablesIntoTheDocument() {
        let c = korean()
        let effects = type("gksrmf", c)
        #expect(commits(effects) == ["한"])
        #expect(c.markedText == "글")
        let space = c.handleKeyDown(spaceKey)
        #expect(commits(space) == ["글"])
        #expect(!space.handled)
        #expect(c.markedText.isEmpty)
    }

    @Test func backspaceTakesBackAJamoThenGoesToTheApp() {
        let c = korean()
        _ = type("ekfr", c)
        #expect(c.markedText == "닭")
        #expect(c.handleKeyDown(backspaceKey).handled)
        #expect(c.markedText == "달")
        _ = c.handleKeyDown(backspaceKey)
        _ = c.handleKeyDown(backspaceKey)
        _ = c.handleKeyDown(backspaceKey)
        #expect(c.markedText.isEmpty)
        #expect(c.handleKeyDown(backspaceKey) == .passThrough)
    }

    @Test func shiftGivesTenseConsonants() {
        let c = korean()
        _ = c.handleKeyDown(key("r", shift: true))
        _ = c.handleKeyDown(key("k"))
        #expect(c.markedText == "까")
    }

    @Test func koreanInACommandsText() {
        let c = korean()
        _ = c.handleKeyDown(at)
        _ = type("tr", c)
        #expect(c.draft == "@tr")
        _ = c.handleKeyDown(tab)
        #expect(c.draft == "@translate ")
        _ = type("dkssud", c)
        #expect(c.draft == "@translate 안")
        #expect(c.markedText.hasSuffix(" 안녕"))
        let run = c.handleKeyDown(enterKey)
        #expect(c.sentText == "안녕")
        #expect(run.effects.contains { if case .startConversion = $0 { return true } else { return false } })
    }

    @Test func shiftGoesThroughTheLanguagesInOrder() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.hangulTables = PackData.hangul
        c.inputLanguages = [.english, .french, .korean, .chinese]
        c.setInputMode(.english)
        #expect(c.inputLanguage == .english)
        let toFrench = shiftTap(c, at: 10)
        #expect(c.inputLanguage == .french)
        #expect(toFrench.contains(.inputLanguageChanged(.french)))
        _ = shiftTap(c, at: 11)
        #expect(c.inputLanguage == .korean)
        _ = shiftTap(c, at: 12)
        #expect(c.inputLanguage == .chinese)
        _ = shiftTap(c, at: 13)
        #expect(c.inputLanguage == .english)
    }

    @Test func withoutThePackKeysAreLetters() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.korean)
        #expect(c.handleKeyDown(key("g")) == .passThrough)
    }

    @Test func switchingFinishesTheSyllable() {
        let c = korean()
        _ = type("gks", c)
        let effects = shiftTap(c, at: 20)
        #expect(commits(effects) == ["한"])
        #expect(c.inputLanguage == .english)
        #expect(c.markedText.isEmpty)
    }

    @Test func frenchTypesLettersAsTheAppGetsThem() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.inputLanguages = [.english, .french]
        c.setInputMode(.french)
        #expect(c.inputLanguage == .french)
        #expect(c.handleKeyDown(KeyEvent(keyCode: 0, characters: "q")) == .passThrough)
    }

    @Test func dictationListensInTheInputLanguage() {
        let c = korean()
        c.voiceEnabled = true
        _ = c.handleFlagsChanged(keyCode: VirtualKey.function, modifiers: .function, timestamp: 1)
        let effects = c.voiceHoldElapsed()
        #expect(effects.contains(.startVoice(id: 1, language: .korean)))
    }

    func holdToTalk(_ c: Composer, at t: Double) -> [Composer.Effect] {
        c.voiceEnabled = true
        _ = c.handleFlagsChanged(keyCode: VirtualKey.function, modifiers: .function, timestamp: t)
        return c.voiceHoldElapsed()
    }

    @Test func dictationFinishesTheSyllableFirst() {
        let c = korean()
        _ = type("gks", c)
        let start = holdToTalk(c, at: 1)
        #expect(commits(start) == ["한"])
        #expect(start.contains(.startVoice(id: 1, language: .korean)))
        #expect(commits(c.voiceFinished("hello", id: 1)) == ["hello"])
        #expect(c.markedText.isEmpty)
        let d = korean()
        _ = d.handleKeyDown(at)
        _ = type("tr", d)
        _ = d.handleKeyDown(tab)
        _ = type("dkssud", d)
        _ = holdToTalk(d, at: 1)
        _ = d.voiceFinished("hello", id: 1)
        #expect(d.draft == "@translate 안녕 hello")
    }

    @Test func aCommandsLettersAreEnglishAfterKorean() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.hangulTables = PackData.hangul
        c.inputLanguages = [.chinese, .korean]
        c.setInputMode(.chinese)
        _ = shiftTap(c, at: 1)
        #expect(c.inputLanguage == .korean)
        _ = shiftTap(c, at: 2)
        #expect(c.inputLanguage == .chinese)
        _ = c.handleKeyDown(at)
        _ = type("imes", c)
        _ = c.handleKeyDown(tab)
        #expect(c.draft == "@imessage ")
        #expect(c.inputLanguage == .english)
        _ = type("wang", c)
        #expect(c.draft == "@imessage wang")
        #expect(c.markedText == "imessage › wang")
        #expect(holdToTalk(c, at: 3).contains(.startVoice(id: 1, language: .english)))
        _ = c.handleKeyDown(escKey)
        _ = c.handleKeyDown(escKey)
        #expect(c.draft.isEmpty)
        #expect(c.inputLanguage == .chinese)
    }

    @Test func codeInsideKoreanTextIsTypedInLetters() {
        let c = korean()
        _ = c.handleKeyDown(at)
        _ = type("tr", c)
        _ = c.handleKeyDown(tab)
        _ = type("dkssud", c)
        _ = c.handleKeyDown(spaceKey)
        _ = c.handleKeyDown(at)
        _ = type("js", c)
        _ = c.handleKeyDown(tab)
        _ = type("print", c)
        #expect(c.draft == "@translate 안녕 @js print")
        _ = c.handleKeyDown(spaceKey)
        _ = type("gk", c)
        #expect(c.draft == "@translate 안녕 @js print ")
        #expect(c.markedText.hasSuffix(" 하"))
        let d = korean()
        _ = d.handleKeyDown(at)
        _ = type("tr", d)
        _ = d.handleKeyDown(tab)
        _ = type("dkssud", d)
        _ = d.handleKeyDown(spaceKey)
        _ = d.handleKeyDown(at)
        _ = type("js", d)
        _ = d.handleKeyDown(tab)
        _ = shiftTap(d, at: 1)
        #expect(d.inputLanguage == .korean)
        _ = type("gk", d)
        #expect(d.markedText.hasSuffix("js › 하"))
    }

    @Test func aSyllableBeingTypedIsAComposition() {
        let c = korean()
        _ = type("gk", c)
        #expect(c.markedText == "하")
        #expect(c.isComposing)
        #expect(c.phase == .drafting)
        c.setInputMode(.english)
        #expect(c.inputLanguage == .korean)
        #expect(commits(c.commitAsTyped()) == ["하"])
        #expect(!c.isComposing)
        _ = type("gk", c)
        _ = c.handleKeyDown(backspaceKey)
        _ = c.handleKeyDown(backspaceKey)
        #expect(!c.isComposing)
        _ = type("gk", c)
        _ = c.handleKeyDown(spaceKey)
        #expect(!c.isComposing)
        _ = type("gk", c)
        _ = c.appTookMarkedText()
        #expect(c.markedText.isEmpty && !c.isComposing)
        #expect(commits(c.commitAll()).isEmpty)
    }

    @Test func anOptionTapSendsTheSyllableToo() {
        let c = korean()
        c.actionKey = .optionTap
        _ = c.handleKeyDown(at)
        _ = type("tr", c)
        _ = c.handleKeyDown(tab)
        _ = type("dkssud", c)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftOption, modifiers: [.option, .leftOption], timestamp: 1)
        let run = c.handleFlagsChanged(keyCode: VirtualKey.leftOption, modifiers: [], timestamp: 1.1)
        #expect(run.contains { if case .startConversion(input: "안녕", id: _) = $0 { return true } else { return false } })
        #expect(c.hangul.isEmpty)
    }

    @Test func removingTheKoreanPackLeavesKorean() {
        let c = korean()
        c.hangulTables = nil
        #expect(c.inputLanguage == .english)
    }

    @Test func deletingThePackMidSyllable() {
        let c = korean()
        _ = type("gk", c)
        c.hangulTables = nil
        #expect(!c.isComposing && c.phase == .idle && c.markedText.isEmpty)
        let d = korean()
        _ = d.handleKeyDown(at)
        _ = type("tr", d)
        _ = d.handleKeyDown(tab)
        _ = type("dkssud", d)
        d.hangulTables = nil
        #expect(d.draft == "@translate 안녕" && d.hangul.isEmpty && d.phase == .drafting)
    }

    @Test func configKeepsUnknownLanguagesOutAndLayoutsByLanguage() throws {
        let json = #"{"inputLanguages": ["ko", "xx", "fr"], "keyboardLayouts": {"fr": "com.apple.keylayout.French-PC"}, "uiLanguage": "fr"}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        #expect(config.inputLanguages == [.korean, .french])
        #expect(config.uiLanguage == "fr")
        #expect(config.keyboardLayout(for: .french) == "com.apple.keylayout.French-PC")
        #expect(Config.default.keyboardLayout(for: .french) == "com.apple.keylayout.French")
        #expect(Config.default.keyboardLayout(for: .english) == nil)
    }
}
