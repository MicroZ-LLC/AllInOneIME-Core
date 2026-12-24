import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteRepairShortcutAcceptanceTests {
    static let draft = AutocompleteChatToday.draft
    static let otherDraft = "The budget is fine with"

    enum Field: String, CaseIterable, Sendable { case theSameDraft, anotherDraft, noTextTold }

    static func pauseGoesOn(_ rig: AutocompleteChatRig, _ field: Field, shortcutAfter seconds: TimeInterval?) {
        rig.es.clock.advance(seconds ?? 0.3)
        if seconds != nil { rig.used.use(.systemShortcut) }
        switch field {
        case .theSameDraft, .noTextTold: break
        case .anotherDraft:
            rig.reader.gives(AutocompleteChatRig.budget)
            rig.host.document = otherDraft
        }
        rig.pauseEnds(after: AutocompleteChatRig.pause - (seconds ?? 0.3))
    }

    static func expectNothingAsked(_ rig: AutocompleteChatRig, beyond count: Int = 0, _ note: String = "") {
        #expect(rig.nothingGoes(beyond: count), "a request went \(note)")
        #expect(rig.reader.runs == count, "the messages were read \(note)")
        #expect(rig.host.ghost == nil, "gray text shows \(note)")
    }

    @Test(arguments: Field.allCases, [0.1, 0.3, 0.55])
    func r1_aShortcutOnlyTheAppSawStopsThePause(_ field: Field, after seconds: TimeInterval) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.tellsNoText = field == .noTextTold
            rig.type(Self.draft)
            Self.pauseGoesOn(rig, field, shortcutAfter: seconds)
            Self.expectNothingAsked(rig)
        }
    }

    @Test(arguments: Field.allCases)
    func r1_withNoShortcutTheSamePauseAsks(_ field: Field) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.tellsNoText = field == .noTextTold
            rig.type(Self.draft)
            Self.pauseGoesOn(rig, field, shortcutAfter: nil)
            rig.answered()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1 && rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test(arguments: [0, 0.01, 0.03, 0.05])
    func r1_theLetterThatStartedThePauseDoesNotCountNorThoseBefore(late seconds: TimeInterval) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            for letter in Self.draft {
                rig.used.keyTyped()
                rig.es.clock.advance(seconds)
                rig.host.type(String(letter))
                rig.es.clock.advance(0.12)
            }
            rig.pauseEnds(after: AutocompleteChatRig.pause - 0.12)
            rig.answered()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1 && rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test(arguments: [0, 0.05])
    func r1_aShortcutAfterALateLetterStopsThePause(late seconds: TimeInterval) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.document = String(Self.draft.dropLast())
            rig.used.keyTyped()
            rig.es.clock.advance(seconds)
            rig.host.type(String(Self.draft.suffix(1)))
            Self.pauseGoesOn(rig, .theSameDraft, shortcutAfter: 0.2)
            Self.expectNothingAsked(rig)
        }
    }

    @Test func r1_aShortcutBeforeTheLastLetterDoesNotStopThePause() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type(String(Self.draft.dropLast()))
            rig.es.clock.advance(0.2)
            rig.used.use(.systemShortcut)
            rig.es.clock.advance(0.2)
            rig.type(String(Self.draft.suffix(1)))
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1)
        }
    }

    @Test(arguments: Field.allCases)
    func r1_aKeyAfterItStartsTheNextPauseAndThatOneAsks(_ field: Field) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.tellsNoText = field == .noTextTold
            rig.type(Self.draft)
            Self.pauseGoesOn(rig, field, shortcutAfter: 0.3)
            Self.expectNothingAsked(rig)
            rig.es.clock.advance(1)
            rig.type(" all")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1)
            switch field {
            case .theSameDraft: #expect(rig.user.hasSuffix("<before>\(Self.draft) all</before>"))
            case .anotherDraft: #expect(rig.user.hasSuffix("<before>\(Self.otherDraft) all</before>") && rig.user.contains("one more look"))
            case .noTextTold: #expect(!rig.user.contains(Self.draft), "what was typed before the shortcut may be another chat's")
            }
        }
    }

    @Test func r1_aSecondShortcutStopsTheNextPauseToo() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.type(Self.draft)
            for letter in [" ", "a"] {
                Self.pauseGoesOn(rig, .theSameDraft, shortcutAfter: 0.3)
                Self.expectNothingAsked(rig)
                rig.type(letter)
            }
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1)
        }
    }

    @Test(arguments: Field.allCases)
    func r1_aPauseThatBackspaceStartedIsStoppedToo(_ field: Field) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.tellsNoText = field == .noTextTold
            rig.type(Self.draft + "xy")
            rig.es.clock.advance(0.2)
            rig.backspace(2)
            Self.pauseGoesOn(rig, field, shortcutAfter: 0.3)
            Self.expectNothingAsked(rig, "after ⌫")
            rig.type(" ")
            Self.pauseGoesOn(rig, field, shortcutAfter: 0.3)
            Self.expectNothingAsked(rig, "after ⌫ and a letter")
            rig.type("all")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1)
        }
    }

    @Test(arguments: Field.allCases)
    func r1_whereNoKeyIsEverToldAllIsAsBefore(_ field: Field) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.host.session.services.keyPressedWithin = SessionServices(
                converter: rig.host.session.services.converter, loadSettings: rig.host.session.services.loadSettings).keyPressedWithin
            rig.host.tellsNoText = field == .noTextTold
            rig.type(Self.draft)
            Self.pauseGoesOn(rig, field, shortcutAfter: 0.3)
            rig.answered()
            #expect(rig.requests.count == 1 && rig.reader.runs == 1 && rig.host.ghost == " tomorrow at noon.")
        }
    }

    @Test(arguments: [true, false])
    func r1_aKeptSuggestionDoesNotShowEither(shortcut: Bool) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(app: ESRig.editor)
            rig.reader.apps.withLock { $0 = [] }
            rig.write("See you")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 1 && rig.host.ghost == " tomorrow at noon.")
            rig.anotherChat([])
            rig.write("See you")
            #expect(rig.host.ghost == nil)
            Self.pauseGoesOn(rig, .theSameDraft, shortcutAfter: shortcut ? 0.3 : nil)
            #expect(rig.nothingGoes(beyond: 1) && rig.host.ghost == (shortcut ? nil : " tomorrow at noon."))
        }
    }

    @Test func r1_inAnAppThatIsNoChatAppNothingIsAskedEither() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(app: ESRig.editor)
            rig.type(Self.draft)
            Self.pauseGoesOn(rig, .anotherDraft, shortcutAfter: 0.3)
            Self.expectNothingAsked(rig)
        }
    }
}
