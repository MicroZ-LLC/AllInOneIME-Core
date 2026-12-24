import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct QuestionDraftsTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let en = PanelPresenter(config: .default, language: "en")

    static let written = """
        Here are three versions of your note.

        ```drafts
        Hi Ann, could we move the meeting to [day]?
        ---
        Hello Ann,

        Would [day] work for the meeting instead?
        ---
        Ann, can we meet on [day]?
        ```
        """
    static let versions = ["Hi Ann, could we move the meeting to [day]?", "Hello Ann,\n\nWould [day] work for the meeting instead?",
                           "Ann, can we meet on [day]?"]

    @Test func aValidBlockIsReadOutOfTheAnswer() {
        let (answer, versions) = QuestionChat.Drafts.parse(Self.written)
        #expect(answer == "Here are three versions of your note.")
        #expect(versions == Self.versions)
        let after = QuestionChat.Drafts.parse("Done.\n  ``` Drafts \nOne\n---\nTwo\n  ```  \nAsk me to shorten them.")
        #expect(after.answer == "Done.\n\nAsk me to shorten them." && after.versions == ["One", "Two"])
        #expect(QuestionChat.Drafts.parse("```drafts\nOne\n```") == ("", ["One"]))
        let many = "```drafts\r\n" + (1...7).map(String.init).joined(separator: "\r\n---\r\n") + "\r\n---\r\n\r\n```"
        #expect(QuestionChat.Drafts.parse(many).versions == ["1", "2", "3", "4", "5"])
        #expect(QuestionChat.Drafts.parse("```drafts\nOld\n```\nThen:\n```drafts\nNew\n```").versions == ["New"])
    }

    @Test(arguments: ["\r\n", "\r"])
    func otherLineEndsReadAsNewlines(_ end: String) {
        let text = Self.written.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: end)
        let answer = "Here are three versions of your note."
        #expect(QuestionChat.Drafts.parse(text) == (answer, Self.versions))
        #expect(QuestionChat.Drafts.parse(text + end, complete: false) == (answer, Self.versions))
        #expect(QuestionChat.Drafts.parse("Done." + end + "```drafts" + end + "One", complete: false) == ("Done.", []))
        #expect(Converter.lines(text, drafts: true) == Converter.lines(Self.written, drafts: true))
        #expect(QuestionChat.Drafts.parse("Line one\r\r\nLine two") == ("Line one\n\nLine two", []))
        #expect(QuestionChat.Drafts.lines("a\r\r\nb\rc\nd\r\n") == ["a", "", "b", "c", "d", ""])
    }

    @Test func aBlockSplitAcrossStreamedChunks() {
        let text = Self.written
        var shown = ""
        for end in text.indices.dropFirst() + [text.endIndex] {
            let (answer, versions) = QuestionChat.Drafts.parse(String(text[..<end]), complete: false)
            #expect(!answer.contains("`") && !answer.contains("Ann"), "\(text[..<end].count): \(answer)")
            #expect(versions.isEmpty || versions == Self.versions, "\(text[..<end].count): \(versions)")
            #expect(answer.hasPrefix(shown) || shown.hasPrefix(answer), "\(shown) → \(answer)")
            if answer.count > shown.count { shown = answer }
        }
        #expect(QuestionChat.Drafts.parse(text).versions == Self.versions)
        for partial in ["Done.\n`", "Done.\n``", "Done.\n```", "Done.\n```dr", "Done.\n```drafts", "Done.\n```drafts\nOne\n--",
                        "Done.\n```drafts\nOne\n---\nTw", "Done.\n```drafts\nOne\n---\nTwo\n``"] {
            #expect(QuestionChat.Drafts.parse(partial, complete: false) == ("Done.", []), "\(partial)")
        }
    }

    @Test func noBlockIsTheAnswerAsItIs() {
        for text in ["Rust is a systems language.", "", "Line one\nLine two\n", "Use `cargo new`."] {
            #expect(QuestionChat.Drafts.parse(text) == (text, []), "\(text)")
            #expect(QuestionChat.Drafts.parse(text, complete: false) == (text, []), "\(text)")
        }
    }

    @Test func aMalformedBlockGivesNoVersions() {
        #expect(QuestionChat.Drafts.parse("Sure.\n```drafts\n---\n```") == ("Sure.\n---", []))
        #expect(QuestionChat.Drafts.parse("Sure.\n```drafts\n\n```\nBye.") == ("Sure.\n\nBye.", []))
        let unclosed = "Sure.\n```drafts\nOne\n---\nTwo"
        #expect(QuestionChat.Drafts.parse(unclosed, complete: false) == ("Sure.", []), "still coming in: hidden")
        #expect(QuestionChat.Drafts.parse(unclosed) == (unclosed, []), "all in: shown")
        #expect(Converter.lines(unclosed, drafts: true, complete: false) == unclosed)
        #expect(Converter.lines(unclosed, drafts: true) == "Sure.\nOne\n---\nTwo", "all in: its fence goes")
        let other = "Sure.\n```draft\nOne\n```"
        #expect(QuestionChat.Drafts.parse(other) == (other, []))
    }

    @Test func aCodeBlockInAnAnswerToAQuestionIsNotOne() {
        let answer = "Use this:\n```swift\nlet x = 1\n```"
        #expect(QuestionChat.Drafts.parse(answer) == (answer, []))
        #expect(QuestionChat.Drafts.parse("Use this:\n```swift\nlet x = 1\n```\n```drafts\nA\n```").versions == ["A"])
    }

    @Test func everyBlockGoesAndACodeBlockInAVersionStaysInIt() {
        let two = "First try:\n```drafts\nOld one\n---\nOld two\n```\nBetter:\n```drafts\nNew one\n---\nNew two\n```"
        #expect(QuestionChat.Drafts.parse(two) == ("First try:\n\nBetter:", ["New one", "New two"]))
        let code = "Here:\n```drafts\nRun this:\n```swift\nlet a = 1\n---\nlet b = 2\n```\nThen ship.\n---\nSecond\n```"
        #expect(QuestionChat.Drafts.parse(code) == ("Here:", ["Run this:\nlet a = 1\n---\nlet b = 2\nThen ship.", "Second"]))
        #expect(Converter.lines(code, drafts: true) == code)
        #expect(QuestionChat.Drafts.parse("Here:\n```drafts\nRun this:\n```swift\nlet a = 1\n```", complete: false) == ("Here:", []))
        #expect(Converter.lines("Here:\n```drafts\nA\n```swift\nx\n```", drafts: true) == "Here:\nA\nx")
        #expect(Prompt.draftsRule.contains("No line inside a version is only ---.") && Prompt.commandVersion == 6)
    }

    @Test func aRoundIsWrittenBackAsTheModelWroteIt() {
        let (answer, versions) = QuestionChat.Drafts.parse(Self.written)
        let round = QuestionChat.Round(question: "move the meeting", answer: answer, versions: versions)
        #expect(QuestionChat.Round(question: "move the meeting", written: round.written) == round)
        #expect(QuestionChat.Round(question: "q", answer: "plain").written == "plain")
    }

    @Test func theConverterKeepsOnlyTheDraftsFences() {
        let text = "Code:\n```swift\nlet x = 1\n```\n```drafts\nOne\n```"
        #expect(Converter.lines(text) == "Code:\nlet x = 1\nOne")
        #expect(Converter.lines(text, drafts: true) == "Code:\nlet x = 1\n```drafts\nOne\n```")
    }

    @Test func aWritingTaskShowsTheBlocksFirstVersionAsItComesIn() throws {
        let text = "I fixed the greeting.\n```drafts\nHello there!\n---\nHi there!\n```"
        let opened = try #require(text.range(of: "```drafts")).upperBound
        for end in text.indices.dropFirst() where end >= opened {
            let shown: String? = QuestionChat.Drafts.writing(String(text[..<end]), complete: false)
            #expect(shown.map { "Hello there!".hasPrefix($0) && !$0.isEmpty } ?? true, "\(text[..<end].debugDescription): \(String(describing: shown))")
        }
        let all: String? = QuestionChat.Drafts.writing(text, complete: true)
        #expect(all == "Hello there!")
        let unclosed: String? = QuestionChat.Drafts.writing(String(text.dropLast(4)), complete: true)
        #expect(unclosed == "Hello there!")
    }

    @Test func aWritingTaskShowsNothingWhileItsLastLineMayOpenTheBlock() throws {
        let text = "I fixed the greeting.\n```drafts\nHello there!\n---\nHi there!\n```"
        let fence = try #require(text.range(of: "```drafts"))
        for end in text.indices where end > fence.lowerBound && end <= fence.upperBound {
            let shown: String? = QuestionChat.Drafts.writing(String(text[..<end]), complete: false)
            #expect(shown == nil, "\(text[..<end].debugDescription): \(String(describing: shown))")
        }
        let code: String? = QuestionChat.Drafts.writing("I fixed the greeting.\n```swift", complete: false)
        #expect(code?.hasPrefix("I fixed the greeting.") == true, "\(String(describing: code))")
    }

    @Test func thePromptAsksForVersionsWhenWriting() {
        let system = Prompt.commandSystem(.question)
        #expect(system.hasSuffix(" " + Prompt.draftsRule) && system.contains(Prompt.liveDataRule))
        for words in ["```drafts", "---", "2 or 3", "email", "language", "no facts", "question", "add no block"] {
            #expect(Prompt.draftsRule.contains(words), "\(words)")
        }
        #expect(!(Prompt.liveDataRule + Prompt.draftsRule).contains { "\n\"\\/".contains($0) })
        for command in [Command.improve, .translate, .edit, .agent] { #expect(!Prompt.commandSystem(command).contains("drafts")) }
        #expect(!Prompt.liveDataRule.contains("drafts") && system.hasSuffix(Prompt.liveDataRule + " " + Prompt.draftsRule))
    }

    func asked(_ first: String = Self.written, remember: Bool = false) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = remember
        c.now = { Date(timeIntervalSince1970: 7) }
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("move the meeting", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine(first)]), isFinal: true, id: 1)
        return c
    }

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func followUp(_ c: Composer, _ question: String, reply: String) {
        type(question, c)
        let id = c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first
        if let id { _ = c.receive(ConversionResult(versions: [CandidateLine(reply)]), isFinal: true, id: id) }
    }

    @Test func theVersionsAreTheRowsNumberedFromOne() throws {
        let c = asked()
        try #require(c.isQuestionChat && c.phase == .choosing)
        #expect(c.chatRounds == [QuestionChat.Round(question: "move the meeting", answer: "Here are three versions of your note.",
                                                    versions: Self.versions)])
        #expect(c.choices.map(\.text) == Self.versions && c.choices.map(\.label) == ["1", "2", "3"])
        let model = en.model(for: c)
        #expect(model.rows.map(\.text) == ["Q: move the meeting", "A: Here are three versions of your note."] + Self.versions)
        #expect(model.rows.map(\.chatLine) == [.question(badge: "You", prefix: "Q: ", round: nil), .answer(badge: "AI", prefix: "A: "),
                                               .version, .version, .version])
        #expect(model.rows.map(\.label) == ["", "", "1", "2", "3"] && model.rows.map(\.choice) == [nil, nil, 0, 1, 2])
        #expect(model.rows.map(\.pickable) == [false, false, true, true, true] && !model.rows.contains(where: \.compact))
        #expect(model.chat?.inserts == 2, "⇧⏎'s mark on version 1 while the line is selected")
        #expect(model.footer == "⏎ ask · ⇧⏎ insert · 1–3 pick · Esc close")
        #expect(PanelPresenter(config: .default, language: "zh-Hans").model(for: c).footer == "⏎ 追问 · ⇧⏎ 上屏 · 1–3 选 · Esc 关闭")
    }

    @Test func theNextQuestionsLineIsSelectedNotAVersion() {
        let c = asked()
        #expect(c.chatHighlight == nil && en.model(for: c).highlighted == nil)
        type("shorter", c)
        #expect(c.refineText == "shorter" && c.chatHighlight == nil && c.isQuestionChat)
        let started = c.handleKeyDown(enterKey).effects.contains { if case .startRefine = $0 { true } else { false } }
        #expect(started)
        let d = asked()
        #expect(commits(d.handleKeyDown(enterKey)).isEmpty && d.isQuestionChat && d.chatHighlight == nil)
    }

    @Test func arrowsMoveIntoTheRowsEscAndTypingGoBack() {
        for key in [downKey, upKey] {
            let c = asked()
            _ = c.handleKeyDown(key)
            #expect(c.chatHighlight == 0 && en.model(for: c).highlighted == 2, "\(key)")
        }
        let c = asked()
        _ = c.handleKeyDown(downKey)
        _ = c.handleKeyDown(downKey)
        #expect(c.chatHighlight == 1 && en.model(for: c).highlighted == 3 && en.model(for: c).chat?.inserts == 3, "the mark follows")
        _ = c.handleKeyDown(upKey)
        #expect(c.chatHighlight == 0)
        let back = c.handleKeyDown(escKey).effects
        #expect(c.chatHighlight == nil && c.isQuestionChat && !back.contains(.hidePanel), "Esc: back to the line")
        _ = c.handleKeyDown(downKey)
        type("x", c)
        #expect(c.chatHighlight == nil && c.refineText == "x", "a letter: back to the line, typed on it")
        _ = c.handleKeyDown(escKey)
        let closed = c.handleKeyDown(escKey).effects
        #expect(!c.isLevelTwo && closed.contains(.hidePanel) && commits(closed).isEmpty, "Esc on the line closes")
    }

    @Test func shiftReturnInsertsTheLatestContent() {
        #expect(commits(asked().handleKeyDown(shiftEnterKey)) == [Self.versions[0]])
        let c = asked()
        _ = c.handleKeyDown(downKey)
        _ = c.handleKeyDown(downKey)
        #expect(commits(c.handleKeyDown(shiftEnterKey)) == [Self.versions[1]] && c.phase == .idle)
        let d = asked()
        type("and sign it", d)
        #expect(commits(d.handleKeyDown(shiftEnterKey)) == [Self.versions[0]] && d.refineText.isEmpty)
        let plain = asked("Rust is a systems language.")
        #expect(plain.choices.map(\.label) == ["1"] && commits(plain.handleKeyDown(shiftEnterKey)) == ["Rust is a systems language."])
    }

    @Test func digitsPickVersionsOrPinyin() {
        #expect(commits(asked().handleKeyDown(k("3"))) == [Self.versions[2]])
        #expect(commits(asked().handleKeyDown(k("4"))).isEmpty, "no 4th version")
        let c = asked()
        type("make it 2", c)
        #expect(c.refineText == "make it 2" && c.isQuestionChat)
        let d = Composer(engine: FakeEngine(), actionKey: .enter)
        d.remembersQuestions = false
        d.setInputMode(.english)
        _ = d.handleKeyDown(at)
        type("question", d)
        _ = d.handleKeyDown(tab)
        type("move it", d)
        _ = d.handleKeyDown(enterKey)
        _ = d.receive(ConversionResult(versions: [CandidateLine(Self.written)]), isFinal: true, id: 1)
        _ = d.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
        _ = d.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        type("nihao", d)
        #expect(d.refineIsComposing)
        let picked = d.handleKeyDown(k("2"))
        #expect(commits(picked).isEmpty && d.refineText == "拟好" && d.isQuestionChat)
    }

    @Test func whileStreamingNoHalfBlockIsShown() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("move the meeting", c)
        _ = c.handleKeyDown(enterKey)
        let half = String(Self.written.prefix(70))
        _ = c.receive(ConversionResult(versions: [CandidateLine(half, isComplete: false)]), isFinal: false, id: 1)
        #expect(c.chatRounds.last?.versions == [] && c.chatRounds.last?.answer == "Here are three versions of your note.")
        _ = c.receive(ConversionResult(versions: [CandidateLine(Self.written + "\n", isComplete: false)]), isFinal: false, id: 1)
        #expect(c.chatPicks.map(\.text) == Self.versions && !c.chatPicks.contains(where: Composer.picks) && c.choices.isEmpty)
        _ = c.handleKeyDown(downKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine(Self.written)]), isFinal: true, id: 1)
        #expect(c.choices.allSatisfy(Composer.picks) && c.chatHighlight == nil)
    }

    @Test func earlierRoundsAreReachedWithUpPastTheFirstVersion() {
        let c = asked("Rust is a systems language.")
        followUp(c, "write an email about it", reply: Self.written)
        #expect(c.choices.map(\.text) == Self.versions && c.choices.map(\.label) == ["1", "2", "3"])
        #expect(c.chatPicks.map(\.text) == ["Rust is a systems language."] + Self.versions)
        #expect(c.chatPicks.map(\.label) == ["", "1", "2", "3"])
        let model = en.model(for: c)
        #expect(model.rows.map(\.chatLine) == [.question(badge: "You", prefix: "Q: ", round: "Round 1"), .answer(badge: "AI", prefix: "A: "),
                                               .question(badge: "You", prefix: "Q: ", round: "Round 2"), .answer(badge: "AI", prefix: "A: "),
                                               .version, .version, .version])
        #expect(model.rows.map(\.label) == ["", "", "", "", "1", "2", "3"] && model.rows.map(\.choice) == [nil, 0, nil, nil, 1, 2, 3])
        #expect(model.rows.prefix(2).allSatisfy { $0.kind == .original } && model.rows.suffix(5).allSatisfy { $0.kind == .translation })
        #expect(commits(c.handleKeyDown(k("1"))) == [Self.versions[0]])
        let d = asked("Rust is a systems language.")
        followUp(d, "write an email about it", reply: Self.written)
        _ = d.handleKeyDown(upKey)
        _ = d.handleKeyDown(upKey)
        #expect(d.chatHighlight == 0 && en.model(for: d).highlighted == 1 && en.model(for: d).chat?.inserts == 1)
        #expect(d.highlighted == 0, "no digit picks the earlier answer: the latest version 1 is the digits' highlight")
        #expect(commits(d.handleKeyDown(shiftEnterKey)) == ["Rust is a systems language."])
        let e = asked("Rust is a systems language.")
        followUp(e, "write an email about it", reply: Self.written)
        followUp(e, "is it fast", reply: "Yes.")
        #expect(e.chatPicks.map(\.label) == ["1", "2", "", "", "3"] && e.choices.map(\.text) == ["Rust is a systems language.", Self.versions[0], "Yes."])
        #expect(e.highlighted == 2 && e.chatHighlight == nil)
        #expect(commits(e.handleKeyDown(k("2"))) == [Self.versions[0]])
    }

    @Test func downPastTheLastRowIsTheLineAgain() {
        let c = asked("Rust is a systems language.")
        followUp(c, "write an email about it", reply: Self.written)
        _ = c.handleKeyDown(downKey)
        #expect(c.chatHighlight == 1, "onto version 1")
        _ = c.handleKeyDown(downKey)
        _ = c.handleKeyDown(downKey)
        #expect(c.chatHighlight == 3)
        _ = c.handleKeyDown(downKey)
        #expect(c.chatHighlight == nil && en.model(for: c).highlighted == nil && c.isQuestionChat, "the line, not round 1's answer")
        for _ in 0..<6 { _ = c.handleKeyDown(upKey) }
        #expect(c.chatHighlight == 0, "the oldest")
        #expect(c.copyableText == "Rust is a systems language.", "⌘C: the row highlighted, an earlier round's too")
    }

    @Test func theHandoffCarriesTheVersions() {
        let rounds = [QuestionChat.Round(question: "move the meeting", answer: "Two versions.", versions: ["One", "Two\nlines"])]
        #expect(ChatHandoff.markdown(rounds) == "**Q:** move the meeting\n\n**A:** Two versions.\n\n1. One\n2. Two\n   lines")
        #expect(ChatHandoff.markdown([QuestionChat.Round(question: "q", answer: "", versions: ["One"])]) == "**Q:** q\n\n**A:**\n\n1. One")
    }

    @Test func savedQuestionsKeepTheVersions() throws {
        let c = asked(remember: true)
        let entry = try #require(c.questionHistory.entries.first)
        #expect(entry.thread == c.chatRounds && entry.thread.first?.versions == Self.versions)
        let data = try JSONEncoder().encode(c.questionHistory)
        let loaded = try JSONDecoder().decode(QuestionHistory.self, from: data)
        #expect(loaded == c.questionHistory)
        let d = Composer(engine: FakeEngine(), actionKey: .enter)
        d.questionHistory = loaded
        d.setInputMode(.english)
        _ = d.handleKeyDown(at)
        type("question", d)
        _ = d.handleKeyDown(tab)
        _ = d.handleKeyDown(k("1"))
        #expect(d.showsSavedAnswer && d.chatRounds == c.chatRounds && d.choices == c.choices)
        #expect(en.model(for: d).rows.map(\.text) == en.model(for: c).rows.map(\.text))
        #expect(en.model(for: d).footer == "⏎ ask · ⇧⏎ insert · 1–3 pick · ⌘R re-ask · ⌘C copy · Esc back")
        #expect(QuestionChat.turns(entry.thread).latest == QuestionChat.Drafts.text(entry.thread[0].answer, versions: Self.versions))
        let old = Data(#"{"entries":[{"question":"q","answer":"a","date":0,"rounds":[{"question":"q","answer":"a"},{"question":"r","answer":"b"}]}]}"#.utf8)
        let before = try JSONDecoder().decode(QuestionHistory.self, from: old)
        #expect(before.entries.first?.thread == [QuestionChat.Round(question: "q", answer: "a"), QuestionChat.Round(question: "r", answer: "b")])
        let rewritten = try #require(String(data: try JSONEncoder().encode(before), encoding: .utf8))
        #expect(!rewritten.contains("versions"), "no versions written where there are none: \(rewritten)")
    }

    @Test func aLongConversationIsSavedAsItsFirstRoundAndTheLatestTwenty() {
        let rounds = (1...30).map { QuestionChat.Round(question: "q\($0)", answer: "a\($0)") }
        let entry = QuestionHistory.Entry(rounds: rounds, date: Date(timeIntervalSince1970: 7))
        #expect(entry.thread.map(\.question) == ["q1"] + (11...30).map { "q\($0)" })
        #expect(entry.question == "q1" && entry.answer == "a30")
        #expect(QuestionHistory.Entry(rounds: Array(rounds.prefix(21)), date: Date()).thread == Array(rounds.prefix(21)))
    }

    func rows(_ text: String, selection: String? = nil, language: Language = .chinese) -> [OneAt.Action] {
        OneAt.actions(OneAt.Input(text: text, selection: selection, commands: Command.builtins, mainLanguage: language))
    }

    @Test func freeTextHasAskAIFirst() {
        for text in ["这家店的菜很好吃", "thank you for the gift", "how do I sort a list", "明天开会改到三点吗"] {
            #expect(Array(rows(text).prefix(3)) == [.write(.question), .write(.translate), .write(.improve)], "\(text): \(rows(text))")
            #expect(rows(text).filter { $0 == .write(.question) }.count == 1)
        }
        #expect(rows("3*7+2").first == .value("23") && rows("3*7+2").last == .write(.question))
        #expect(rows("github.com").first.map { if case .open = $0 { true } else { false } } == true)
        let named = OneAt.actions(OneAt.Input(text: "tr", letters: "tr", commands: Command.builtins, named: [.translate]))
        #expect(named.first == .command(.translate) && named.last == .write(.question), "a command's name: first")
        #expect(rows("", selection: "The report looks good").first == .write(.translate), "a selection: as before")
        #expect(rows("更正式", selection: "这个方案还可以").first == .edit, "an instruction for the selection: Edit first")
    }
}
