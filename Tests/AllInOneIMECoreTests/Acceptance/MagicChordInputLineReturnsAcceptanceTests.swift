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

    @Test(arguments: Line.characters, [true, false])
    func theDraftBackFromTheResultsShowsNoCharacter(trigger: String, found: Bool) async throws {
        try await Chord.inEnglish {
            let composer = Self.composer(trigger)
            let text = "report 5\(trigger)10", shown = "open › \(text)"
            for letter in "open \(text)" { _ = composer.handleKeyDown(letter == " " ? spaceKey : k(String(letter))) }
            #expect(SessionText.panelInput(composer) == PanelModel.Input(text: shown, caret: shown.count),
                    "\(String(describing: SessionText.panelInput(composer)))")
            let effects = composer.handleKeyDown(enterKey).effects
            let id = try #require(effects.compactMap { if case let .search(_, id) = $0 { id } else { nil } }.first, "the premise: \(effects)")
            #expect(SessionText.panelInput(composer) == PanelModel.Input(text: shown, caret: nil), "while it searches")
            let results = ["a", "b"].map { SearchResult(name: $0, path: "/tmp/\($0).txt") }
            _ = found ? composer.receiveSearch(results, id: id) : composer.fail("no results", id: id)
            #expect(composer.isLevelTwo && SessionText.panelInput(composer)?.text == shown, "\(composer.phase)")
            _ = composer.handleKeyDown(escKey)
            #expect(composer.phase == .drafting && composer.draft == "\(trigger)open \(text)", "\(composer.phase), \(composer.draft)")
            #expect(SessionText.panelInput(composer) == PanelModel.Input(text: shown, caret: shown.count),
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
}
