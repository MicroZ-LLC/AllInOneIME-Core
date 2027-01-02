import Foundation
import Testing
@testable import AllInOneIMECore

struct RefineTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    func type(_ text: String, _ composer: Composer) -> [Composer.Effect] {
        text.flatMap { composer.handleKeyDown(k(String($0))).effects }
    }

    func started(_ effects: [Composer.Effect]) -> (Refinement, Int)? {
        effects.lazy.compactMap { if case let .startRefine(request, id) = $0 { return (request, id) } else { return nil } }.first
    }

    @Test func resultsThatArentTheAIsKeepTheirKeys() {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
        _ = composer.handleKeyDown(at)
        for letter in "open" { _ = composer.handleKeyDown(k(String(letter))) }
        _ = composer.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        for letter in "notes" { _ = composer.handleKeyDown(k(String(letter))) }
        _ = composer.handleKeyDown(enterKey)
        _ = composer.receiveSearch([SearchResult(name: "Notes", path: "/Applications/Notes.app")], id: 1)
        #expect(composer.phase == .choosing)
        _ = composer.handleKeyDown(k("x"))
        #expect(composer.phase == .drafting && composer.draft == "@open notesx")
    }

    @Test(arguments: [enterKey, shiftEnterKey]) func editOnASelectionSendsItsRefineLineWithReturn(_ key: KeyEvent) {
        let selected = "First paragraph here.\n\nsecond one, it have errors"
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        composer.readSelection = { Composer.Selection(text: selected, range: 0..<selected.utf16.count) }
        _ = composer.handleKeyDown(at)
        _ = type("i", composer)
        _ = composer.handleKeyDown(tab)
        _ = type("more formal", composer)
        let input = Prompt.editRequest(instruction: "improve: more formal", text: selected)
        #expect(composer.handleKeyDown(enterKey).effects.contains(.startCommand(.edit, input: input, id: 1)))
        _ = composer.receive(ConversionResult(versions: [CandidateLine("The second paragraph has errors.")]),
                             isFinal: true, id: 1)
        _ = type("warmer", composer)
        let refine = started(composer.handleKeyDown(key).effects)?.0
        #expect(refine?.request == .command(.edit, input: input))
        #expect(refine?.turns.last?.instruction == "warmer")
    }

    @Test func commandReturnPicksTheWordsOfARefineLineAndRefines() {
        let selected = "this sentence have a error"
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        composer.readSelection = { Composer.Selection(text: selected, range: 0..<selected.utf16.count) }
        _ = composer.handleKeyDown(at)
        _ = type("i", composer)
        _ = composer.handleKeyDown(tab)
        _ = type("more formal", composer)
        _ = composer.handleKeyDown(enterKey)
        _ = composer.receive(ConversionResult(versions: [CandidateLine("It has an error.")]), isFinal: true, id: 1)
        composer.setInputMode(.chinese)
        _ = type("nihao", composer)
        #expect(composer.refineIsComposing && !composer.isQuestionChat)
        let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
        let response = composer.handleKeyDown(commandReturn)
        #expect(response.handled && started(response.effects)?.0.turns.last?.instruction == "你好", "\(response.effects)")
    }

    @Test func normalRequestsAreUnchangedSinceRelease063() throws {
        let url = try #require(Bundle.module.url(forResource: "prompts-release-0.6.3", withExtension: "json", subdirectory: "Fixtures"))
        let golden = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let current = try #require(JSONSerialization.jsonObject(with: PromptGolden.json(withoutLiveDataRule: true)) as? [String: Any])
        for name in ["question", "question-about-selection", "edit"] {
            #expect((current[name] as? NSDictionary) == (golden[name] as? NSDictionary), "\(name) changed")
        }
        #expect(Prompt.commandVersion == 6)
    }

    @Test func questionRefusesToMakeUpLiveData() {
        let system = Prompt.commandSystem(.question)
        #expect(system.contains(Prompt.liveDataRule))
        for word in ["weather", "news", "prices", "scores", "today", "can't check live information", "general guidance"] {
            #expect(Prompt.liveDataRule.contains(word), "\(word)")
        }
    }
}
