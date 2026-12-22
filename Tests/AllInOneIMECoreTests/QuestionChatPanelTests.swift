import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct QuestionChatPanelTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let en = PanelPresenter(config: .default, language: "en")
    let zh = PanelPresenter(config: .default, language: "zh-Hans")

    static func written(_ versions: [String]) -> String {
        "Here you are.\n\n```drafts\n" + versions.joined(separator: "\n---\n") + "\n```"
    }

    func asked(_ first: String, session: Bool = false) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        c.questionSession = session
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("reply to bob", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine(first)]), isFinal: true, id: 1)
        return c
    }

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    @discardableResult
    func followUp(_ c: Composer, _ question: String, reply: String) -> Bool {
        type(question, c)
        let id = c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first
        guard let id else { return false }
        _ = c.receive(ConversionResult(versions: [CandidateLine(reply)]), isFinal: true, id: id)
        return true
    }

    @Test func oneRoundIsYouAndAIWithTheLineAtTheBottom() {
        let c = asked(Self.written(["Friday works.", "Sure, Friday."]))
        let model = en.model(for: c)
        let chat = model.chat
        #expect(model.transcript && chat != nil)
        #expect(chat?.title == en.modelName && chat?.current == 0 && chat?.earlier == nil)
        #expect(chat?.placeholder == "Ask a follow-up…" && zh.model(for: c).chat?.placeholder == "接着问…")
        #expect(zh.model(for: c).chat?.title == zh.modelName)
        #expect(!model.rows.contains { $0.roundName != nil })
        #expect(model.input == PanelModel.Input(text: "", caret: 0) && model.highlighted == nil)
        #expect(zh.model(for: c).rows.prefix(2).map(\.chatLine) == [.question(badge: "你", prefix: "问：", round: nil),
                                                                     .answer(badge: "AI", prefix: "答：")])
        #expect(chat?.insertKey == PanelPresenter(config: .default, language: "en").terms.shiftEnter)
        type("shorter", c)
        #expect(en.model(for: c).input == PanelModel.Input(text: "shorter", caret: 7))
    }

    @Test func earlierRoundsStayWholeTheirVersionsCompact() {
        let long = String(repeating: "A long answer about the meeting. ", count: 20)
        let c = asked(long + "\n\n" + Self.written(["Friday works.\nSee you then.", "Sure, Friday."]))
        #expect(followUp(c, "more formal", reply: Self.written(["Dear Bob, Friday suits me.", "Dear Bob, Friday is fine."])))
        #expect(followUp(c, "even shorter", reply: Self.written(["Friday.", "Fri works."])))
        let model = en.model(for: c)
        let rounds = model.rows.indices.filter { model.rows[$0].roundName != nil }
        #expect(rounds.map { model.rows[$0].roundName } == ["Round 1", "Round 2", "Round 3"])
        #expect(model.chat?.current == rounds.last && model.chat?.earlier == "↑ Round 2" && model.chat?.title.hasSuffix(" · Round 3") == true)
        let answer = model.rows.first { if case .answer? = $0.chatLine { true } else { false } }
        #expect(answer?.said == long + "\n\nHere you are." && answer?.kind == .original)
        let versions = model.rows.filter { $0.chatLine == .version }
        #expect(versions.map(\.compact) == [true, true, true, true, false, false])
        #expect(versions.map(\.label) == ["", "", "", "", "1", "2"])
        #expect(versions.first?.text == "Friday works. ↵ See you then." && versions.first?.kind == .original)
        #expect(commits(c.handleKeyDown(k("2"))) == ["Fri works."])
    }

    @Test func upFromVersionOneMovesIntoTheEarlierRoundsVersions() {
        let c = asked(Self.written(["Friday works.", "Sure, Friday."]))
        #expect(followUp(c, "more formal", reply: Self.written(["Dear Bob, Friday suits me.", "Dear Bob, Friday is fine."])))
        _ = c.handleKeyDown(downKey)
        #expect(c.chatHighlight == 2)
        _ = c.handleKeyDown(upKey)
        let model = en.model(for: c)
        #expect(c.chatHighlight == 1 && model.highlighted.map { model.rows[$0].text } == "Sure, Friday.")
        #expect(model.highlighted.map { $0 < (model.chat?.current ?? 0) } == true && model.chat?.inserts == model.highlighted)
        #expect(commits(c.handleKeyDown(shiftEnterKey)) == ["Sure, Friday."])
    }

    @Test func theShiftReturnMarkIsOnTheRowItInserts() {
        let plain = asked("Rust is a systems language.")
        #expect(followUp(plain, "who made it", reply: "Graydon Hoare."))
        var model = en.model(for: plain)
        #expect(model.chat?.inserts.map { model.rows[$0].said } == "Graydon Hoare.")
        _ = plain.handleKeyDown(upKey)
        _ = plain.handleKeyDown(upKey)
        model = en.model(for: plain)
        #expect(model.chat?.inserts.map { model.rows[$0].said } == "Rust is a systems language." && model.chat?.inserts == model.highlighted)
        type("why", plain)
        let id = plain.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first
        _ = plain.receive(ConversionResult(versions: [CandidateLine("Because", isComplete: false)]), isFinal: false, id: id ?? 0)
        #expect(en.model(for: plain).chat?.inserts == nil && plain.chatInsertChoice == nil)
    }

    @Test func theFootersDigitsFollowTheRows() {
        let c = asked("One.")
        #expect(en.model(for: c).footer == "⏎ ask · ⇧⏎ insert · 1 pick · Esc close")
        #expect(followUp(c, "two", reply: "Two.") && followUp(c, "three", reply: "Three."))
        #expect(en.model(for: c).footer == "⏎ ask · ⇧⏎ insert · 1–3 pick · Esc close")
        #expect(followUp(c, "write it", reply: Self.written(["A", "B"])))
        #expect(en.model(for: c).footer == "⏎ ask · ⇧⏎ insert · 1–2 pick · Esc close")
    }

    @Test func backspaceOnARowGoesBackToTheLine() {
        let c = asked("Rust is a systems language.")
        #expect(followUp(c, "who made it", reply: "Graydon Hoare."))
        _ = c.handleKeyDown(upKey)
        #expect(c.chatHighlight == 1)
        _ = c.handleKeyDown(backspaceKey)
        #expect(c.chatHighlight == nil && c.chatRound == 2 && c.isQuestionChat)
        _ = c.handleKeyDown(backspaceKey)
        #expect(c.chatRound == 1 && c.isQuestionChat)
        let d = asked("Rust is a systems language.")
        type("whom", d)
        _ = d.handleKeyDown(upKey)
        #expect(d.chatHighlight == 0 && d.refineText == "whom")
        _ = d.handleKeyDown(backspaceKey)
        #expect(d.chatHighlight == nil && d.refineText == "who")
    }

    @Test func anAnswerFinishingKeepsAnEarlierRoundHighlighted() throws {
        let c = asked(Self.written(["Friday works.", "Sure, Friday."]))
        type("more formal", c)
        let id = try #require(c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first)
        _ = c.receive(ConversionResult(versions: [CandidateLine("Dear Bob", isComplete: false)]), isFinal: false, id: id)
        _ = c.handleKeyDown(upKey)
        _ = c.handleKeyDown(upKey)
        #expect(c.chatHighlight == 1, "round 1's version 2")
        _ = c.receive(ConversionResult(versions: [CandidateLine(Self.written(["Dear Bob, Friday suits me.", "Dear Bob, Friday is fine."]))]),
                      isFinal: true, id: id)
        #expect(c.chatHighlight == 1 && en.model(for: c).chat?.inserts == en.model(for: c).highlighted)
        #expect(commits(c.handleKeyDown(shiftEnterKey)) == ["Sure, Friday."])
        let d = asked("Friday works.")
        type("more formal", d)
        let next = try #require(d.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first)
        _ = d.receive(ConversionResult(versions: [CandidateLine("Dear", isComplete: false)]), isFinal: false, id: next)
        _ = d.handleKeyDown(downKey)
        #expect(d.chatHighlight == 1)
        _ = d.receive(ConversionResult(versions: [CandidateLine("Dear Bob.")]), isFinal: true, id: next)
        #expect(d.chatHighlight == nil)
    }

    @Test func aDigitWhileAnAnswerComesInIsTypedNotPicked() throws {
        let c = asked("Rust is a systems language.")
        #expect(followUp(c, "and go", reply: "Go is simpler."))
        type("which is faster", c)
        let id = try #require(c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first)
        _ = c.receive(ConversionResult(versions: [CandidateLine("Rust, mostly.\n```dra", isComplete: false)]), isFinal: false, id: id)
        #expect(c.choices.isEmpty && en.model(for: c).rows.allSatisfy(\.label.isEmpty))
        #expect(commits(c.handleKeyDown(k("1"))).isEmpty && c.refineText == "1" && c.isQuestionChat)
        _ = c.receive(ConversionResult(versions: [CandidateLine("Rust, mostly.\n" + "```drafts\nRust.\n---\nRust, mostly.\n```")]),
                      isFinal: true, id: id)
        #expect(c.choices.map(\.label) == ["1", "2"] && c.refineText == "1")
        let d = asked("Rust is a systems language.")
        #expect(followUp(d, "and go", reply: "Go is simpler."))
        #expect(commits(d.handleKeyDown(k("1"))) == ["Rust is a systems language."], "answered: 1 picks round 1's answer, as before")
    }

    @Test func theRoundsAreWorkedOutOnceForEachChange() throws {
        let c = asked(Self.written(["Friday works.", "Sure, Friday."]))
        _ = en.model(for: c)
        let memo = try #require(c.chatMemo)
        #expect(memo.rounds == c.chatRounds && memo.picks.map(\.text) == ["Friday works.", "Sure, Friday."])
        c.chatMemo?.rounds[0].answer = "kept"
        type("x", c)
        #expect(c.chatRounds[0].answer == "kept" && en.model(for: c).rows[1].said == "kept")
        _ = c.handleKeyDown(backspaceKey)
        let id = try #require({ () -> Int? in
            type("more", c)
            return c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first
        }())
        _ = c.receive(ConversionResult(versions: [CandidateLine("Dear", isComplete: false)]), isFinal: false, id: id)
        #expect(c.chatRounds.map(\.answer) == ["Here you are.", "Dear"] && c.chatMemo?.rounds == c.chatRounds)
    }

    #if canImport(AppKit)
    @MainActor @Test(TaskLanguage("en")) func voiceOverSaysTheLatestAnswerAndThatTheLineIsSelected() throws {
        let c = asked("Rust is a systems language.")
        #expect(followUp(c, "write it to bob", reply: "Here you are.\n\n```drafts\nHi Bob.\n---\nHello Bob.\n```"))
        let model = en.model(for: c)
        #expect(PanelAccessibility.spoken(model) == "AI Here you are.\n1 Hi Bob.\nAsk a follow-up… selected")
        _ = c.handleKeyDown(downKey)
        #expect(PanelAccessibility.spoken(en.model(for: c)) == "1 Hi Bob.")
        _ = c.handleKeyDown(escKey)
        type("shorter", c)
        let id = try #require(c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first)
        #expect(PanelAccessibility.spoken(en.model(for: c)) == "Answering…")
        _ = c.receive(ConversionResult(versions: [CandidateLine("Hi", isComplete: false)]), isFinal: false, id: id)
        #expect(PanelAccessibility.spoken(en.model(for: c)) == "AI Hi\nAsk a follow-up… selected")
        let d = asked("Rust is a systems language.")
        #expect(PanelAccessibility.spoken(en.model(for: d)) == "1 AI Rust is a systems language.\nAsk a follow-up… selected")
    }
    #endif

    @Test func theSessionOffersVersionsAndHasNoLimit() {
        #expect(ClaudeSession.message("q", guide: nil) == "q")
        #expect(ClaudeCodeBackend().arguments(sessionID: "x", resume: false, settings: nil, web: .open)
            .contains { $0.contains(Prompt.draftsRule) })
        #expect(!ClaudeSession.instructions.contains("drafts") && ClaudeSession.earlierInstructions.allSatisfy { !$0.contains("drafts") })
        let c = asked(Self.written(["Friday works.", "Sure, Friday."]), session: true)
        #expect(c.choices.map(\.text) == ["Friday works.", "Sure, Friday."])
        #expect(en.model(for: c).chat?.title == "Claude")
        for round in 2...7 { #expect(followUp(c, "again \(round)", reply: "Answer \(round).") && !c.showsHandoff) }
        #expect(en.model(for: c).chat?.title == "Claude · Round 7")
    }

    @Test func anOldConfigWithTheRoundsStillLoads() throws {
        let old = Data(#"{"questionRounds": 3, "rememberQuestions": false, "questionContinueIn": ["chatgpt", "copy"]}"#.utf8)
        let config = try JSONDecoder().decode(Config.self, from: old)
        #expect(!config.rememberQuestions && config.questionContinueIn == [.chatgpt, .copy])
        #expect(Config.allKeys.contains("questionRounds") && Config.retiredKeys.contains("questionRounds"))
        #expect(Doctor.knownConfigKeys.contains("questionRounds"))
        let written = String(decoding: try JSONEncoder().encode(config), as: UTF8.self)
        #expect(!written.contains("questionRounds"))
        #expect(!ICloudSync.settingsKeys.contains("questionRounds") && ICloudSync.neverSynced.contains("questionRounds"))
    }
}
