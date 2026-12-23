import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadLeavingAcceptanceTests {
    typealias Rig = SelectionReadRig

    static let drafts = ["make it shorter", "translate to Japanese"]
    static let unselected: [Rig.Told] = [.untold, .empty]

    enum Leaving: CaseIterable, Sendable {
        case click, commit

        func leave(_ rig: Rig) { rig.host.send(self == .click ? .pointerDown : .commit) }
    }

    enum Ending: CaseIterable, Sendable {
        case escape, shiftReturn

        var key: KeyEvent { self == .escape ? FakeHost.escape : shiftEnterKey }
    }

    @Test(arguments: Rig.MagicKey.allCases, drafts + ["", "hello", "improve "])
    func theDraftWaitsForItsFieldAndTheLateAnswerIsIgnored(magicKey: Rig.MagicKey, typed: String) async {
        await withInterfaceLanguage("en") {
            for told in Rig.Told.allCases {
                let note = "told \(told)"
                let rig = Rig(magicKey, told: told)
                rig.type(typed)
                let draft = rig.composer.draft
                rig.host.send(.blur)
                #expect(rig.host.session.keepsDraft && rig.host.panel == nil, "\(note): \(rig.shown)")
                rig.expectNothingDone("\(note), left")
                rig.host.answerFieldReads()
                rig.quiet(0.05)
                rig.expectNothingDone("\(note), the late answer")
                #expect(rig.host.session.keepsDraft && rig.composer.selection == nil && rig.host.panel == nil, "\(note): \(rig.shown)")
                rig.host.focus()
                #expect(!rig.host.session.keepsDraft && rig.host.panel != nil && rig.composer.draft == draft, "\(note): \(rig.shown)")
                #expect(!rig.saysReading() && !rig.composer.selectionPending, "\(note): \(rig.shown)")
                rig.expectNothingDone("\(note), back")
            }
        }
    }

    @Test func backInTheFieldReturnAsksOnceWithWhatWasTyped() async {
        await withInterfaceLanguage("en") {
            for typed in ["make it shorter", "hello"] {
                for told in Rig.Told.allCases {
                    let rig = Rig(told: told)
                    rig.type(typed)
                    rig.host.send(.blur)
                    rig.host.focus()
                    rig.press(FakeHost.enter)
                    rig.host.answerFieldReads()
                    rig.expectAskedOnce(aboutSelection: false, holding: [typed], "\(typed), told \(told)")
                }
            }
        }
    }

    @Test(arguments: Ending.allCases)
    func backInTheFieldEscapeLeavesTheSelectedText(ending: Ending) async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type("make it shorter")
            rig.host.send(.blur)
            rig.host.focus()
            rig.press(ending.key)
            rig.expectLeft(document: rig.document, "\(ending)")
        }
    }

    @Test(arguments: Leaving.allCases, Rig.MagicKey.allCases)
    func leavingWithATextSelectedOrNoRangeToldPutsNothingIn(leaving: Leaving, magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for typed in Self.drafts + ["", "hello"] {
                for (told, selected) in [(Rig.Told.notEmpty, true), (.untold, true), (.untold, false)] {
                    let rig = Rig(magicKey, told: told, selected: selected)
                    rig.type(typed)
                    leaving.leave(rig)
                    rig.expectLeft(document: rig.document, "\"\(typed)\", told \(told), selected \(selected)")
                }
            }
        }
    }

    @Test(arguments: Leaving.allCases)
    func leavingWithAReturnWaitingPutsNothingInAndSendsNothing(leaving: Leaving) async {
        await withInterfaceLanguage("en") {
            for typed in Self.drafts {
                for told in [Rig.Told.notEmpty, .untold] {
                    let rig = Rig(told: told)
                    rig.type(typed)
                    rig.press(FakeHost.enter)
                    leaving.leave(rig)
                    rig.expectLeft(document: rig.document, "\(typed), told \(told)")
                }
            }
        }
    }

    @Test(arguments: Leaving.allCases)
    func leavingWithPinyinBeingComposedKeepsTheSelectedText(leaving: Leaving) async {
        await withInterfaceLanguage("en") {
            for typed in ["fanyi gaiduan", "translate gaiduan"] {
                let rig = Rig(chinese: true)
                rig.type(typed)
                leaving.leave(rig)
                rig.expectLeft(document: rig.document, typed)
            }
        }
    }

    @Test(arguments: Leaving.allCases, Rig.MagicKey.allCases)
    func leavingWithAnEmptyRangeToldPutsTheSentenceInAsTyped(leaving: Leaving, magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(magicKey, told: .empty, selected: false)
            rig.type("make it shorter")
            leaving.leave(rig)
            rig.expectLeft(document: rig.holding("make it shorter"), "\(leaving)")
        }
    }

    @Test(arguments: ["c", "x", "z", "a"], drafts)
    func aShortcutThatEndsTheDraftReachesTheAppAndPutsNothingIn(letter: String, typed: String) async {
        await withInterfaceLanguage("en") {
            for returnWaits in [false, true] {
                let rig = Rig()
                rig.type(typed)
                if returnWaits { rig.press(FakeHost.enter) }
                #expect(!rig.press(k(letter, mods: .command)), "Command-\(letter) didn't reach the app")
                rig.expectLeft(document: rig.document, "Command-\(letter), \(typed), Return waits \(returnWaits)")
            }
        }
    }

    @Test(arguments: Ending.allCases, Rig.MagicKey.allCases)
    func endingAfterAKeyEndedTheReadKeepsTheSelectedText(ending: Ending, magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for typed in ["make it shorter", "hello"] {
                let rig = Rig(magicKey)
                rig.type(typed)
                rig.press(Rig.left)
                #expect(!rig.composer.selectionPending)
                rig.press(ending.key)
                rig.expectLeft(document: rig.document, typed)
            }
        }
    }

    @Test(arguments: Ending.allCases, Rig.MagicKey.allCases)
    func endingAfterAKeyEndedTheReadPutsTheTextInWhenNoSelectionWasTold(ending: Ending, magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            for told in Self.unselected {
                let rig = Rig(magicKey, told: told, selected: false)
                rig.type("make it shorter")
                rig.press(Rig.left)
                rig.press(ending.key)
                rig.expectLeft(document: rig.holding("make it shorter"), "told \(told)")
            }
        }
    }

    @Test(arguments: Ending.allCases)
    func endingWhileTheReadGoesOnFollowsWhatItFinds(ending: Ending) async {
        await withInterfaceLanguage("en") {
            for (told, selected) in [(Rig.Told.notEmpty, true), (.untold, true), (.untold, false), (.empty, false)] {
                let note = "told \(told), selected \(selected)"
                let rig = Rig(told: told, selected: selected)
                rig.type("make it shorter")
                rig.press(ending.key)
                rig.expectNothingDone(note)
                rig.host.answerFieldReads()
                rig.expectLeft(document: selected ? rig.document : rig.holding("make it shorter"), note)
            }
        }
    }

    @Test func rightAfterTheSentenceGoesBackToTheAppWithTheTextStillSelected() async {
        await withInterfaceLanguage("en") {
            for typed in ["", "make it shorter"] {
                let rig = Rig()
                rig.type(typed)
                #expect(!rig.press(FakeHost.right), "\"\(typed)\": the key didn't reach the app")
                rig.expectLeft(document: rig.document, "\"\(typed)\"")
            }
        }
    }

    @Test func theNextMagicKeyReadsAgain() async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.type("make it")
            rig.host.send(.pointerDown)
            rig.host.press(FakeHost.at, with: rig.context(follows: true))
            #expect(rig.composer.selectionPending && rig.host.selectionReads.count == 2 && rig.saysReading(), "\(rig.shown)")
            rig.type("make it shorter")
            rig.press(FakeHost.enter)
            rig.host.answerFieldReads()
            rig.expectAskedOnce(aboutSelection: true, holding: ["make it shorter"], "the second time")
        }
    }

    enum SlackAnswer: CaseIterable, Sendable {
        case lineEnd, nothing, late
    }

    @Test(arguments: ["~", "@"], SlackAnswer.allCases)
    func escapeInSlacksEmptyBoxPutsTheTextInWhateverTheReadSays(trigger: String, answer: SlackAnswer) async {
        await withInterfaceLanguage("en") {
            let host = FakeHost(services: Self.slackServices(trigger: trigger))
            host.app = BlankSelectionAcceptanceTests.slack
            host.focus()
            host.composer.setInputMode(.english)
            (host.document, host.selection, host.selectionReadsWait) = ("\n", 0..<1, true)
            var told = host.context
            (told.selection, told.selectionFollows) = (nil, true)
            host.press(trigger == "@" ? FakeHost.at : k(trigger), with: told)
            #expect(host.composer.selectionPending)
            host.type("tr hello")
            if answer == .lineEnd { host.answerFieldReads() }
            if answer == .nothing { host.selectionReadsGiveUp() }
            host.press(FakeHost.escape)
            host.answerFieldReads()
            #expect(host.document.trimmingCharacters(in: .whitespacesAndNewlines) == trigger + "tr hello", "\(host.document)")
            #expect(host.panel == nil && !host.composer.isComposing)
        }
    }

    static func slackServices(trigger: String) -> SessionServices {
        var config = Config.default
        config.uiLanguage = "en"
        config.commandTrigger = trigger
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.programInstalled = { _ in true }
        return services
    }
}
