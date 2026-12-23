import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordInputLineReturnsAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests
    typealias Line = MagicChordInputLineAcceptanceTests

    static let asked = QuestionHistory(entries: [
        QuestionHistory.Entry(question: "how tall is it", answer: "Tall.", date: Date(timeIntervalSince1970: 1_790_000_000)),
        QuestionHistory.Entry(question: "why is it blue", answer: "Light.", date: Date(timeIntervalSince1970: 1_780_000_000)),
    ])

    static func historyHost(_ trigger: String) -> FakeHost {
        let host = Chord.host(trigger: trigger)
        host.session.services.loadQuestionHistory = { asked }
        host.composer.questionHistory = asked
        return host
    }

    @Test(arguments: ["", "tr", "xyzq", "improve hello"])
    func aKeptDraftComesBackWithoutTheCharacter(typed: String) async {
        await Chord.inEnglish {
            let host = Line.opened(typing: typed)
            let (line, draft) = (host.panel?.input, host.composer.draft)
            host.send(.blur)
            host.focus()
            guard !host.composer.draft.isEmpty else {
                #expect(host.panel?.input == nil && typed.isEmpty, "a draft with text comes back: \(typed)")
                return
            }
            #expect(host.composer.draft == draft && host.panel?.input == line, "\(String(describing: host.panel?.input)) after \(String(describing: line))")
            Line.expectNoCharacter("~", host, "back with \(typed.debugDescription)")
            host.type("a")
            Line.expectNoCharacter("~", host, "typed on")
        }
    }

    @Test(arguments: Line.characters)
    func aQuestionAskedAgainShowsNoCharacter(trigger: String) async {
        await Chord.inEnglish {
            let host = Self.historyHost(trigger)
            host.press(Chord.chordKey)
            host.type("question ")
            let recent = host.panel?.rows.map(\.text) ?? []
            #expect(recent.contains("how tall is it"), "the premise: the recent questions are listed: \(recent)")
            Line.expectLine("question › ", host, "the list of recent questions")
            host.press(FakeHost.down)
            Line.expectNoCharacter(trigger, host, "one highlighted")
            host.press(FakeHost.enter)
            #expect(host.composer.isLevelTwo, "the premise: the saved answer is shown: \(host.composer.phase)")
            let texts = MagicChordNamesAcceptanceTests.texts(host.panel)
            #expect(texts.allSatisfy { !$0.contains(trigger) && !$0.contains(Line.wide(trigger)) }, "\(texts)")
            host.press(FakeHost.escape)
            #expect(!host.composer.isLevelTwo)
            if host.panel?.input != nil { Line.expectNoCharacter(trigger, host, "Escape in the answer") }
        }
    }

    @Test(arguments: Line.characters)
    func theDraftBackFromTheResultsShowsNoCharacter(trigger: String) async {
        await Chord.inEnglish {
            let host = Line.opened(trigger: trigger, typing: "note 5\(trigger)10")
            _ = host.composer.commitAll()
            let composer = Self.composer(trigger)
            for letter in "translate 5\(trigger)10" { _ = composer.handleKeyDown(k(String(letter))) }
            let effects = composer.handleKeyDown(enterKey).effects
            let id = Self.request(effects)
            #expect(id != nil, "the premise: it is asked: \(effects)")
            #expect(SessionText.panelInput(composer)?.text == "translate › 5\(trigger)10", "\(String(describing: SessionText.panelInput(composer)))")
            _ = composer.receive(ConversionResult(versions: [CandidateLine("Done.", isComplete: true)]), isFinal: true, id: id ?? 0)
            #expect(composer.isLevelTwo, "\(composer.phase)")
            _ = composer.handleKeyDown(escKey)
            #expect(composer.phase == .drafting && composer.draft == "\(trigger)translate 5\(trigger)10", "\(composer.phase), \(composer.draft)")
            let shown = "translate › 5\(trigger)10"
            #expect(SessionText.panelInput(composer) == PanelModel.Input(text: shown, caret: shown.count),
                    "\(String(describing: SessionText.panelInput(composer)))")
        }
    }

    @Test func aRequestThatFailedComesBackWithoutTheCharacter() async {
        await Chord.inEnglish {
            let composer = Self.composer("~")
            for letter in "improve hello" { _ = composer.handleKeyDown(k(String(letter))) }
            let id = Self.request(composer.handleKeyDown(enterKey).effects)
            _ = composer.fail("no network", id: id ?? 0)
            #expect(composer.phase == .failed("no network"), "\(composer.phase)")
            _ = composer.handleKeyDown(escKey)
            #expect(SessionText.panelInput(composer) == PanelModel.Input(text: "improve › hello", caret: 15),
                    "\(String(describing: SessionText.panelInput(composer)))")
        }
    }

    @Test func aDraftPutBackFromOutsideShowsNoCharacter() async {
        await Chord.inEnglish {
            let host = Chord.host()
            #expect(host.composer.restoreDraft(.note, text: "milk 5~10") != nil)
            #expect(SessionText.panelInput(host.composer) == PanelModel.Input(text: "note › milk 5~10", caret: 16),
                    "\(String(describing: SessionText.panelInput(host.composer)))")
        }
    }

    static func composer(_ trigger: String) -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        composer.remembersQuestions = false
        (composer.commandTrigger, composer.magicChord, composer.commandTriggerOn) = (trigger, Chord.chord, false)
        _ = composer.handleKeyDown(Chord.chordKey)
        return composer
    }

    static func request(_ effects: [Composer.Effect]) -> Int? {
        effects.compactMap {
            switch $0 {
            case let .startConversion(_, id): id
            case let .startCommand(_, _, id): id
            default: nil
            }
        }.first
    }
}
