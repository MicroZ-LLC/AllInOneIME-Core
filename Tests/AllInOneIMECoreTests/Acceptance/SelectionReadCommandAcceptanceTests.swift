import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadCommandAcceptanceTests {
    typealias Rig = SelectionReadRig

    enum Start: CaseIterable, Sendable {
        case enter, keypadEnter, commandReturn, optionSpace, optionTap, space

        func press(_ rig: Rig) {
            switch self {
            case .enter: rig.press(FakeHost.enter)
            case .keypadEnter: rig.press(Rig.keypadEnter)
            case .commandReturn: rig.press(Rig.commandReturn)
            case .optionSpace:
                rig.composer.actionKey = .optionSpace
                rig.press(AllInOneIMETestSupport.optionSpace)
            case .optionTap:
                rig.composer.actionKey = .optionTap
                rig.tapOption()
            case .space:
                rig.composer.actionKey = .space
                rig.press(FakeHost.space)
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, [false, true])
    func improveSpaceReturnTypedAtOnceImprovesTheSelection(magicKey: Rig.MagicKey, chinese: Bool) async {
        await withInterfaceLanguage("en") {
            for told in Rig.Told.allCases {
                let note = "told \(told)"
                let rig = Rig(magicKey, told: told, chinese: chinese)
                rig.type("improve ")
                rig.expectStillReading("\(note), picked")
                #expect(rig.composer.draftCommand == .improve, "\(note): \(rig.shown)")
                rig.press(FakeHost.enter)
                rig.expectStillReading("\(note), Return")
                rig.host.answerFieldReads()
                rig.expectAskedOnce(aboutSelection: true, note)
                #expect(rig.composer.activeCommand == .improve, "\(note)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func translateWithATextUsesTheSelectionWithIt(magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(magicKey)
            rig.type("translate to Japanese")
            rig.expectStillReading("typed")
            rig.press(FakeHost.enter)
            rig.expectStillReading("Return")
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["Japanese"], "\(magicKey)")
            #expect(rig.composer.activeCommand == .translate)
        }
    }

    @Test(arguments: Start.allCases)
    func everyKeyThatStartsWaitsForTheRead(start: Start) async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type("improve ")
            start.press(rig)
            rig.expectStillReading("\(start)")
            start.press(rig)
            rig.expectStillReading("\(start) again")
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, "\(start)")
        }
    }

    @Test(arguments: Start.allCases, ["improve ", "translate to Japanese ", "question "])
    func withNothingSelectedItIsAsWhenPressedAfterTheRead(start: Start, typed: String) async {
        await withInterfaceLanguage("en") {
            for told in [Rig.Told.untold, .empty] {
                let after = Rig(told: told, selected: false)
                after.host.answerFieldReads()
                after.type(typed)
                start.press(after)
                after.quietOnceAnswered(0.4)
                let during = Rig(told: told, selected: false)
                during.type(typed)
                start.press(during)
                during.expectStillReading("\(start) \(typed)")
                during.host.answerFieldReads()
                during.quietOnceAnswered(0.4)
                #expect(during.state == after.state, "\(start) \(typed): \(during.state) / \(after.state)")
                if typed == "improve " { #expect(during.requests.isEmpty && during.host.panel?.detail != nil, "the notice: \(during.shown)") }
            }
        }
    }

    @Test(arguments: Start.allCases)
    func typingTakesTheWaitingStartBack(start: Start) async {
        await withInterfaceLanguage("en") {
            for (key, draft) in [(k("x"), "@translate to Dutch x"), (backspaceKey, "@translate to Dutch")] {
                let rig = Rig()
                rig.type("translate to Dutch ")
                start.press(rig)
                rig.press(key)
                rig.expectStillReading("\(start), \(key)")
                rig.host.answerFieldReads()
                rig.quiet()
                rig.expectNothingDone("\(start), \(key)")
                #expect(rig.composer.draft == draft && rig.composer.selection?.text == Rig.selected, "\(start): \(rig.shown)")
            }
        }
    }

    @Test(arguments: [false, true])
    func escapeInACommandsDraftEndsItAtOnce(returnWaits: Bool) async {
        await withInterfaceLanguage("en") {
            for told in Rig.Told.allCases {
                for typed in ["improve ", "translate to Japanese"] {
                    let rig = Rig(told: told)
                    rig.type(typed)
                    if returnWaits { rig.press(FakeHost.enter) }
                    #expect(rig.press(FakeHost.escape))
                    rig.expectLeft(document: rig.document, "\(typed), told \(told)")
                    #expect(rig.host.panel == nil)
                }
            }
        }
    }

    @Test(arguments: ["open ", "settings ", "reply ", "tasks ", "reminder "])
    func aCommandWithoutTheSelectionEndsTheReadAtTheNextKey(typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type(typed)
            try #require(rig.composer.draftCommand.map { $0.name + " " } == typed, "\(rig.shown)")
            #expect(!rig.saysReading(), "\(rig.shown)")
            rig.press(k("x"))
            #expect(!rig.composer.selectionPending && rig.composer.draft == "@" + typed + "x", "\(rig.shown)")
            rig.host.answerFieldReads()
            #expect(rig.composer.selection == nil, "the late answer is ignored")
        }
    }

    @Test func aScriptCommandEndsTheReadAtTheNextKey() async throws {
        try await withInterfaceLanguage("en") {
            let folder = ScriptFolder()
            folder.add("greet.sh", script(["title Greet", "argument1 {\"type\": \"text\", \"optional\": true}"]))
            let index = folder.load()
            let rig = Rig { services in services.loadExtensions = { _, _ in index } }
            let name = try #require(rig.composer.commands.first { $0.script != nil }?.name)
            rig.type(name + " ")
            try #require(rig.composer.draftCommand?.script != nil, "\(rig.shown)")
            #expect(!rig.saysReading(), "\(rig.shown)")
            rig.press(k("x"))
            #expect(!rig.composer.selectionPending, "\(rig.shown)")
        }
    }

    @Test(arguments: [("en", "Reading the selection…"), ("zh-Hans", "正在读取选中的文字…")])
    func thePanelSaysItReadsInTheCommandsDraft(language: String, words: String) async {
        await withInterfaceLanguage(language) {
            let rig = Rig(language: language)
            rig.type("translate ")
            #expect(rig.saysReading(words), "picked: \(rig.shown)")
            rig.type("to Dutch")
            #expect(rig.saysReading(words), "typed: \(rig.shown)")
            rig.press(FakeHost.enter)
            #expect(rig.saysReading(words), "Return waits: \(rig.shown)")
            rig.press(k("x"))
            rig.host.answerFieldReads()
            #expect(rig.host.panel != nil && !rig.saysReading(words), "landed: \(rig.shown)")

            let ended = Rig(language: language)
            ended.type("translate to")
            ended.press(Rig.left)
            #expect(ended.host.panel != nil && !ended.composer.selectionPending && !ended.saysReading(words), "ended: \(ended.shown)")
        }
    }

    @Test func aClickedPinyinCandidateKeepsTheRead() async {
        await withInterfaceLanguage("en") {
            let rig = Rig(chinese: true)
            rig.type("translate gaiduanyidian")
            #expect(rig.host.panel?.rows.count == 2, "the premise: \(rig.shown)")
            rig.host.send(.pick(1))
            rig.expectStillReading("clicked")
            #expect(rig.composer.draft == "@translate 改短一店", "\(rig.shown)")
            rig.press(FakeHost.enter)
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["改短一店"], "Return")
        }
    }
}
