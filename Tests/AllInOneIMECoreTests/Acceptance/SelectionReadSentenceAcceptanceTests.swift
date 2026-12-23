import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadSentenceAcceptanceTests {
    typealias Rig = SelectionReadRig

    static let sentences = ["make it shorter", "shorter, please (two lines)", "is it clear? why not", "3 bullet points"]
    static let ends: [(told: Rig.Told, selected: Bool)] = [(.notEmpty, true), (.untold, true), (.empty, true), (.untold, false), (.empty, false)]

    @Test(arguments: Rig.MagicKey.allCases, sentences)
    func aSentenceTypedAtOnceAsksOnceWhenTheReadLands(magicKey: Rig.MagicKey, sentence: String) async {
        await withInterfaceLanguage("en") {
            for (told, selected) in Self.ends {
                let note = "told \(told), selected \(selected)"
                let rig = Rig(magicKey, told: told, selected: selected)
                rig.type(sentence)
                rig.expectStillReading("\(note), typed")
                rig.press(FakeHost.enter)
                rig.expectStillReading("\(note), Return")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: selected, holding: [sentence], note)
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func aReadThatGivesUpAsksWithoutASelection(magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for told in [Rig.Told.untold, .empty] {
                let rig = Rig(magicKey, told: told, selected: false)
                rig.type("how do planes fly")
                rig.press(FakeHost.enter)
                rig.host.selectionReadsGiveUp()
                rig.expectAskedOnce(aboutSelection: false, holding: ["how do planes fly"], "told \(told)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, [true, false])
    func pinyinWordsPickedWithSpaceStayInTheRequest(magicKey: Rig.MagicKey, selected: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(magicKey, told: selected ? .notEmpty : .empty, selected: selected, chinese: true)
            rig.type("fanyi gaiduanyidian ")
            rig.expectStillReading("two words")
            rig.press(FakeHost.enter)
            rig.expectStillReading("Return")
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: selected, holding: ["翻译改短一点"], "selected \(selected)")
        }
    }

    @Test func aDigitAndACommaWhileComposingPickTheWordAndKeepTheRead() async {
        await withInterfaceLanguage("en") {
            for (keys, word) in [("gaiduanyidian2", "改短一店"), ("gaiduanyidian,", "改短一点，")] {
                let rig = Rig(chinese: true)
                rig.type(keys)
                rig.expectStillReading(keys)
                #expect(rig.composer.draft == "@" + word, "\(keys): \(rig.shown)")
                rig.press(FakeHost.enter)
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: [word], keys)
            }
        }
    }

    static let startKeys = [k("h"), k("H", mods: .shift), k("3"), k("(", mods: .shift), k("，"), k("？", mods: .shift), k("（", mods: .shift)]
    static let laterKeys = [FakeHost.space, k(","), k("."), k("-"), k("'"), k("?", mods: .shift), k("!", mods: .shift), k(":", mods: .shift)]

    @Test func theKeysThatOnlyTypeKeepTheReadGoing() async {
        await withInterfaceLanguage("en") {
            for key in Self.startKeys {
                #expect(Rig().composer.whileSelectionIsRead(key) == .edits, "alone: \(key)")
            }
            let typed = Rig()
            typed.type("h")
            for key in Self.startKeys + Self.laterKeys {
                #expect(typed.composer.whileSelectionIsRead(key) == .edits, "typed: \(key)")
            }
            let shiftSpace = KeyEvent(keyCode: VirtualKey.space, characters: " ", modifiers: .shift)
            #expect(typed.composer.whileSelectionIsRead(shiftSpace) == .edits)
            let composing = Rig(chinese: true)
            composing.type("nihao")
            for key in Self.startKeys + Self.laterKeys {
                #expect(composing.composer.whileSelectionIsRead(key) == .edits, "composing: \(key)")
            }
        }
    }

    @Test(arguments: [Rig.MagicKey.at, .tilde])
    func aSpaceOrPunctuationRightAfterTheKeyGoesIntoTheFieldWithIt(magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for (key, text) in [(FakeHost.space, " "), (k(","), ","), (k("?"), "?"), (k("."), ".")] {
                let rig = Rig(magicKey, told: .empty, selected: false)
                rig.host.appTypesKeys = true
                #expect(rig.composer.whileSelectionIsRead(key) == .settles, "\(text)")
                rig.press(key)
                rig.expectLeft(document: rig.holding(text), "\"\(text)\"")
            }
        }
    }

    @Test func aSpaceTypedAfterAWaitingReturnTakesItBack() async {
        await withInterfaceLanguage("en") {
            for selected in [true, false] {
                let rig = Rig(told: selected ? .notEmpty : .empty, selected: selected)
                rig.type("make it")
                rig.press(FakeHost.enter)
                rig.type(" shorter")
                rig.expectStillReading("typed on")
                rig.host.answerFieldReads()
                rig.quiet()
                rig.expectNothingDone("the Return was taken back")
                #expect(rig.composer.draft == "@make it shorter", "\(rig.shown)")
                rig.press(FakeHost.enter)
                rig.expectAskedOnce(aboutSelection: selected, holding: ["make it shorter"], "Return again")
            }
        }
    }

    @Test func returnHeldDownOrPressedAgainAsksOnce() async {
        await withInterfaceLanguage("en") {
            for again in [FakeHost.enter, Rig.repeatedReturn, Rig.keypadEnter, Rig.commandReturn] {
                let rig = Rig()
                rig.type("make it shorter")
                for key in [FakeHost.enter, again, again] { rig.press(key) }
                rig.expectStillReading("\(again)")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, holding: ["make it shorter"], "\(again)")
            }
        }
    }

    @Test func switchingTheInputModeInTheSentenceKeepsTheRead() async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type("tone: ")
            rig.tapShift()
            rig.type("gaiduanyidian ")
            rig.expectStillReading("both modes")
            #expect(rig.composer.draft == "@tone: 改短一点", "\(rig.shown)")
            rig.press(FakeHost.enter)
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["tone: 改短一点"], "both modes")
        }
    }

    @Test func deletingAWholeSentenceStillKeepsTheRead() async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type("a b")
            for _ in 0..<3 { rig.press(backspaceKey) }
            rig.expectStillReading("deleted")
            #expect(rig.composer.draft == "@")
            rig.type("make it shorter")
            rig.press(FakeHost.enter)
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["make it shorter"], "typed again")
        }
    }

    @Test(arguments: [("en", "Reading the selection…"), ("zh-Hans", "正在读取选中的文字…")])
    func thePanelSaysItReadsInTheListUntilTheReadEnds(language: String, words: String) async {
        await withInterfaceLanguage(language) {
            let lands = Rig(language: language)
            #expect(lands.saysReading(words), "\(lands.shown)")
            for character in "make it, please" {
                lands.type(String(character))
                #expect(lands.saysReading(words), "after \(character): \(lands.shown)")
            }
            lands.press(FakeHost.enter)
            #expect(lands.saysReading(words), "Return waits: \(lands.shown)")
            lands.press(k("x"))
            lands.host.answerFieldReads()
            #expect(lands.host.panel != nil && !lands.saysReading(words), "landed: \(lands.shown)")

            let ended = Rig(language: language)
            ended.type("make it")
            ended.press(Rig.left)
            #expect(ended.host.panel != nil && !ended.composer.selectionPending && !ended.saysReading(words), "ended: \(ended.shown)")
        }
    }
}
