import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct QuestionDraftsAcceptanceTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let shiftReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)

    func option(_ digit: Int) -> KeyEvent {
        let codes: [UInt16] = [0x1D, 0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]
        return KeyEvent(keyCode: codes[digit], characters: "¡", charactersIgnoringModifiers: String(digit), modifiers: .option)
    }

    static let question = "reply to bob that friday works"
    static let reply = "Here are a few ways to say it."
    static let versions = ["Hi Bob,\n\nThanks for the update. Friday works for me.\n\nBest,\nAnn",
                           "Thanks, Bob. Friday is fine.",
                           "Friday works. Thanks!"]
    static func block(_ versions: [String]) -> String { "```drafts\n" + versions.joined(separator: "\n---\n") + "\n```" }
    static let drafted = reply + "\n\n" + block(versions) + "\n"
    static let formalAnswer = "Two formal ones."
    static let formal = ["Dear Bob, Friday suits me well. Kind regards, Ann", "Dear Bob, Friday is convenient. Regards, Ann"]
    static let draftedFormal = formalAnswer + "\n" + block(formal)
    static let plain = "Rust is a systems programming language."
    static let codeAnswer = """
    Use `git reset`:

    ```bash
    git reset --soft HEAD~1
    ---
    git status
    ```

    ---

    The word drafts in prose, or `drafts` in code, means nothing here.
    """

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func answer(_ text: String, complete: Bool = true) -> ConversionResult {
        ConversionResult(versions: [CandidateLine(text, isComplete: complete)])
    }

    func started(_ effects: [Composer.Effect]) -> (Refinement, Int)? {
        effects.lazy.compactMap { if case let .startRefine(r, id) = $0 { return (r, id) } else { return nil } }.first
    }

    func remembered(_ effects: [Composer.Effect]) -> [QuestionHistory.Entry] {
        effects.compactMap { if case let .rememberQuestion(entry) = $0 { return entry } else { return nil } }
    }

    func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    func panel(_ c: Composer, _ language: String = "en", config: Config = .default) -> PanelModel {
        PanelPresenter(config: config, language: language, terms: .mac).model(for: c)
    }

    func onTheLine(_ c: Composer) -> Bool { panel(c).highlighted == nil }

    func highlightedRow(_ c: Composer) -> String? {
        let model = panel(c)
        guard let row = model.highlighted, model.rows.indices.contains(row), c.choices.indices.contains(c.highlighted) else {
            return nil
        }
        let text = c.choices[c.highlighted].text
        return model.rows[row].text.contains(String(text.prefix { !$0.isNewline })) ? text : nil
    }

    func asking(remember: Bool = false, handoff: [ChatHandoff.Destination] = [.claudeCode, .claudeWeb, .chatgpt, .copy]) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.handoffChoices = handoff
        c.remembersQuestions = remember
        c.now = { Date(timeIntervalSince1970: 7) }
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type(Self.question, c)
        #expect(c.handleKeyDown(enterKey).effects.first == .startCommand(.question, input: Self.question, id: 1))
        return c
    }

    func asked(_ text: String = drafted) -> Composer {
        let c = asking()
        _ = c.receive(answer(text), isFinal: true, id: 1)
        #expect(c.isQuestionChat && c.phase == .choosing)
        return c
    }

    @discardableResult
    func followUp(_ c: Composer, _ question: String, answer text: String) -> [Composer.Effect] {
        type(question, c)
        let run = started(c.handleKeyDown(enterKey).effects)
        #expect(run?.0.turns.last?.instruction == question)
        return run.map { c.receive(answer(text), isFinal: true, id: $0.1) } ?? []
    }

    func throughTheFile(_ entries: [QuestionHistory.Entry]) throws -> QuestionHistory {
        let folder = TestScratch.temporary("question-drafts-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("recent-questions.json")
        var history = QuestionHistory()
        for entry in entries.reversed() { history.record(entry) }
        try history.write(to: url)
        let back = QuestionHistory.load(from: url)
        #expect(back == history)
        return back
    }

    func savedPicked(_ history: QuestionHistory) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = true
        c.questionHistory = history
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        _ = c.handleKeyDown(k("1"))
        #expect(c.showsSavedAnswer && c.isQuestionChat)
        return c
    }

    @Test func aValidBlockIsParsedAndStripped() {
        let parsed = QuestionChat.Drafts.parse(Self.drafted)
        #expect(trimmed(parsed.answer) == Self.reply)
        #expect(parsed.versions == Self.versions)
        let zh = QuestionChat.Drafts.parse(Self.block(["周五可以，谢谢！", "好的，周五见。"]))
        #expect(zh.versions == ["周五可以，谢谢！", "好的，周五见。"] && trimmed(zh.answer).isEmpty)
    }

    @Test func noBlockIsTheAnswerAsToday() {
        for text in [Self.plain, ""] {
            let parsed = QuestionChat.Drafts.parse(text)
            #expect(parsed.answer == text && parsed.versions.isEmpty)
        }
        let c = asked(Self.plain)
        #expect(c.chatRounds == [QuestionChat.Round(question: Self.question, answer: Self.plain)])
        #expect(c.choices.map(\.text) == [Self.plain] && c.choices.map(\.label) == ["1"])
    }

    @Test func aMalformedBlockLeavesTheRoundAsToday() {
        let unclosed = Self.reply + "\n\n```drafts\n" + Self.versions.joined(separator: "\n---\n")
        let empty = [Self.reply + "\n\n```drafts\n```", Self.reply + "\n\n```drafts\n---\n\n---\n```"]
        let otherTag = [Self.reply + "\n\n```draft\nA\n---\nB\n```", Self.reply + "\n\n```json\n[\"A\", \"B\"]\n```"]
        for text in [unclosed] + empty + otherTag {
            let parsed = QuestionChat.Drafts.parse(text)
            #expect(parsed.versions.isEmpty, "\(text.debugDescription)")
            #expect(parsed.answer.contains(Self.reply), "\(text.debugDescription)")
        }
        for text in [unclosed] + otherTag {
            #expect(QuestionChat.Drafts.parse(text).answer == text, "\(text.debugDescription)")
            let c = asked(text)
            #expect(c.chatRounds.last?.answer == text && c.choices.map(\.text) == [text], "\(text.debugDescription)")
        }
    }

    @Test func aBlockInAPlainQuestionsAnswerIsNeverVersions() {
        let parsed = QuestionChat.Drafts.parse(Self.codeAnswer)
        #expect(parsed.versions.isEmpty && parsed.answer == Self.codeAnswer)
        let c = asked(Self.codeAnswer)
        #expect(c.chatRounds.last?.answer == Self.codeAnswer && c.choices.map(\.text) == [Self.codeAnswer])
        #expect(commits(c.handleKeyDown(shiftReturn)) == [Self.codeAnswer])
    }

    @Test func everyStreamedPrefixParsesToAllTheVersionsOrNone() {
        let text = Self.drafted
        var end = text.startIndex
        while end < text.endIndex {
            let versions = QuestionChat.Drafts.parse(String(text[..<end])).versions
            #expect(versions.isEmpty || versions == Self.versions, "\(String(text[..<end]).debugDescription)")
            end = text.index(after: end)
        }
        #expect(QuestionChat.Drafts.parse(text).versions == Self.versions)
    }

    @Test func aBlockStreamedInChunksIsNeverShownHalfAndArrivesWhole() throws {
        let c = asking()
        let text = Self.drafted
        let tagLine = try #require(text.range(of: "```drafts\n")).upperBound
        let closing = try #require(text.range(of: "\n```", options: .backwards)).lowerBound
        var end = text.index(after: text.startIndex)
        while end < text.endIndex {
            let prefix = String(text[..<end])
            _ = c.receive(answer(prefix, complete: false), isFinal: false, id: 1)
            #expect(c.isQuestionChat, "\(prefix.debugDescription)")
            let pickable = c.choices.filter(Composer.picks).map(\.text)
            #expect(pickable.allSatisfy(Self.versions.contains), "\(prefix.debugDescription): \(pickable)")
            if end >= tagLine {
                #expect(trimmed(c.chatRounds.last?.answer ?? "") == Self.reply, "\(prefix.debugDescription)")
                #expect(!panel(c).rows.contains { $0.text.contains("```") }, "\(prefix.debugDescription)")
            }
            if end >= tagLine, end <= closing {
                #expect(commits(c.handleKeyDown(shiftReturn)).isEmpty && c.isQuestionChat, "\(prefix.debugDescription)")
            }
            end = text.index(after: end)
        }
        _ = c.receive(answer(text), isFinal: true, id: 1)
        #expect(c.phase == .choosing && trimmed(c.chatRounds.last?.answer ?? "") == Self.reply)
        #expect(c.choices.map(\.text) == Self.versions && c.choices.allSatisfy(\.isComplete))
        #expect(onTheLine(c))
    }

    @Test func theLatestRoundsVersionsAreTheRows() {
        let c = asked()
        #expect(c.chatRounds.map(\.question) == [Self.question])
        #expect(c.chatRounds.map { trimmed($0.answer) } == [Self.reply])
        #expect(c.choices.map(\.text) == Self.versions && c.choices.map(\.label) == ["1", "2", "3"])
        #expect(c.choices.allSatisfy(Composer.picks))
        let rows = panel(c).rows.map(\.text)
        #expect(rows.contains { $0.contains(Self.reply) } && !rows.contains { $0.contains("```") }, "\(rows)")
        #expect(Self.versions.dropFirst().allSatisfy { version in rows.contains { $0.contains(version) } }, "\(rows)")
        followUp(c, "more formal", answer: Self.draftedFormal)
        #expect(c.chatRounds.map { trimmed($0.answer) } == [Self.reply, Self.formalAnswer])
        #expect(c.choices.map(\.text) == Self.formal && c.choices.map(\.label) == ["1", "2"])
        let later = panel(c).rows.map(\.text)
        #expect(later.contains { $0.contains(Self.reply) } && later.contains { $0.contains(Self.formalAnswer) }, "\(later)")
        #expect(!later.contains { $0.contains("```") }, "\(later)")
    }

    @Test func withoutVersionsInTheLatestRoundTheRowsAreAsToday() {
        let c = asked()
        followUp(c, "what day is it", answer: "Thursday.")
        #expect(c.chatRounds.map { trimmed($0.answer) } == [Self.reply, "Thursday."])
        #expect(c.choices.last?.text == "Thursday." && c.choices.filter { $0.text == "Thursday." }.count == 1)
        #expect(c.choices.map(\.label) == (1...c.choices.count).map(String.init))
        #expect(onTheLine(c))
    }

    @Test func afterAnAnswerTheContinueLineIsSelected() {
        for text in [Self.drafted, Self.plain] {
            let c = asked(text)
            #expect(onTheLine(c), "\(text)")
            var effects: [Composer.Effect] = []
            for ch in "make it shorter" { effects += c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))).effects }
            #expect(commits(effects).isEmpty && c.refineText == "make it shorter" && onTheLine(c))
            let run = started(c.handleKeyDown(enterKey).effects)
            #expect(run?.0.turns.last?.instruction == "make it shorter")
            #expect(c.isQuestionChat && c.chatRound == 2)
            _ = c.receive(answer(Self.draftedFormal), isFinal: true, id: run?.1 ?? 0)
            #expect(c.choices.map(\.text) == Self.formal && onTheLine(c))
        }
    }

    @Test func typingNeverInserts() {
        for text in [Self.drafted, Self.plain] {
            let c = asked(text)
            var effects = c.handleKeyDown(spaceKey).effects + c.handleKeyDown(enterKey).effects
            #expect(commits(effects).isEmpty && started(effects) == nil && c.isQuestionChat && onTheLine(c), "\(text)")
            for ch in "ok, in 2 days" { effects += c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))).effects }
            #expect(commits(effects).isEmpty && c.refineText == "ok, in 2 days" && c.isQuestionChat && onTheLine(c), "\(text)")
        }
    }

    @Test func arrowsMoveIntoTheRowsAndShiftReturnInsertsTheRowHighlighted() {
        for arrow in [downKey, upKey] {
            let c = asked()
            #expect(commits(c.handleKeyDown(arrow)).isEmpty && c.isQuestionChat)
            let row = highlightedRow(c)
            #expect(row.map(Self.versions.contains) == true, "\(String(describing: row))")
            #expect(commits(c.handleKeyDown(shiftReturn)) == [row].compactMap { $0 } && c.phase == .idle)
        }
        var moved = 0
        for arrow in [downKey, upKey] {
            let c = asked()
            _ = c.handleKeyDown(downKey)
            let first = highlightedRow(c)
            _ = c.handleKeyDown(arrow)
            guard let row = highlightedRow(c), row != first else { continue }
            moved += 1
            #expect(Self.versions.contains(row))
            #expect(commits(c.handleKeyDown(shiftReturn)) == [row])
        }
        #expect(moved > 0, "↑ or ↓ moves from one version to another")
    }

    @Test func escOnARowGoesBackToTheLineAndEscOnTheLineCloses() {
        let c = asked()
        _ = c.handleKeyDown(downKey)
        #expect(highlightedRow(c) != nil)
        let back = c.handleKeyDown(escKey).effects
        #expect(commits(back).isEmpty && c.isQuestionChat && onTheLine(c))
        let closed = c.handleKeyDown(escKey).effects
        #expect(commits(closed).isEmpty && c.phase == .idle && !c.isLevelTwo)
    }

    @Test func aLetterOnARowGoesBackToTheLineAndIsTyped() {
        let c = asked()
        _ = c.handleKeyDown(upKey)
        #expect(highlightedRow(c) != nil)
        let effects = c.handleKeyDown(k("s")).effects
        #expect(commits(effects).isEmpty && c.refineText == "s" && c.isQuestionChat && onTheLine(c))
    }

    @Test func shiftReturnOnTheEmptyLineInsertsVersionOne() {
        let c = asked()
        #expect(onTheLine(c) && c.refineText.isEmpty)
        #expect(commits(c.handleKeyDown(shiftReturn)) == [Self.versions[0]] && c.phase == .idle)
        let d = asked()
        followUp(d, "more formal", answer: Self.draftedFormal)
        #expect(onTheLine(d))
        #expect(commits(d.handleKeyDown(shiftReturn)) == [Self.formal[0]] && d.phase == .idle)
    }

    @Test func shiftReturnOnTheEmptyLineWithoutVersionsInsertsTheLatestAnswer() {
        let c = asked(Self.plain)
        #expect(commits(c.handleKeyDown(shiftReturn)) == [Self.plain] && c.phase == .idle)
        let d = asked()
        followUp(d, "what day is it", answer: "Thursday.")
        #expect(onTheLine(d))
        #expect(commits(d.handleKeyDown(shiftReturn)) == ["Thursday."])
    }

    @Test func shiftReturnWithAFollowUpHalfTypedDropsItAndInserts() {
        let c = asked()
        type("make it sh", c)
        #expect(commits(c.handleKeyDown(shiftReturn)) == [Self.versions[0]] && c.phase == .idle && c.refineText.isEmpty)
        let d = asked(Self.plain)
        type("and the", d)
        #expect(commits(d.handleKeyDown(shiftReturn)) == [Self.plain] && d.phase == .idle && d.refineText.isEmpty)
    }

    @Test func aDigitWithNothingTypedInsertsThatRow() {
        for (digit, version) in zip(["1", "2", "3"], Self.versions) {
            let c = asked()
            #expect(commits(c.handleKeyDown(k(digit))) == [version] && c.phase == .idle, "\(digit)")
        }
        let c = asked()
        _ = c.handleKeyDown(downKey)
        #expect(commits(c.handleKeyDown(k("2"))) == [Self.versions[1]])
        let d = asked()
        followUp(d, "more formal", answer: Self.draftedFormal)
        #expect(commits(d.handleKeyDown(k("2"))) == [Self.formal[1]])
        let e = asked(Self.plain)
        #expect(commits(e.handleKeyDown(k("1"))) == [Self.plain])
    }

    @Test func aDigitWithTextTypedIsPartOfTheQuestion() {
        let c = asked()
        type("in 2", c)
        #expect(c.refineText == "in 2" && c.isQuestionChat && onTheLine(c))
    }

    @Test(MacTerms()) func withPinyinTypedDigitsPickCandidates() {
        let c = asked()
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        #expect(c.inputLanguage == .chinese)
        type("nihao", c)
        let effects = c.handleKeyDown(k("2")).effects
        #expect(commits(effects).isEmpty && c.refineText == "拟好" && c.isQuestionChat)
    }

    @Test(MacTerms()) func theFooterSaysAskInsertPickClose() {
        let c = asked()
        let en = panel(c, "en").footer
        #expect(en == "⏎ ask · ⇧⏎ insert · 1–3 pick · Esc close", "\(en)")
        let zh = panel(c, "zh-Hans").footer
        let chinese = zh.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        #expect(chinese && zh != en && zh.contains("⇧⏎") && zh.contains("1–3") && zh.contains("Esc"), "\(zh)")
        #expect(zh.replacingOccurrences(of: "⇧⏎", with: "").contains("⏎"), "\(zh)")
    }

    @Test func aRoundsVersionsAreSavedAndShowTheSameRows() throws {
        let c = asking(remember: true)
        let entry = try #require(remembered(c.receive(answer(Self.drafted), isFinal: true, id: 1)).first)
        #expect(c.questionHistory.entries.first == entry)
        #expect(entry.question == Self.question && entry.thread.map { trimmed($0.answer) } == [Self.reply])
        let d = savedPicked(try throughTheFile([entry]))
        #expect(d.chatRounds.map { trimmed($0.answer) } == [Self.reply])
        #expect(d.choices.map(\.text) == Self.versions && d.choices.map(\.label) == ["1", "2", "3"])
        #expect(onTheLine(d))
        #expect(commits(d.handleKeyDown(shiftReturn)) == [Self.versions[0]])
    }

    @Test func aSavedConversationShowsItsLatestRoundsVersions() throws {
        let c = asking(remember: true)
        _ = c.receive(answer(Self.drafted), isFinal: true, id: 1)
        let entry = try #require(remembered(followUp(c, "more formal", answer: Self.draftedFormal)).first)
        #expect(c.questionHistory.entries.first == entry)
        #expect(entry.thread.map(\.question) == [Self.question, "more formal"])
        #expect(entry.thread.map { trimmed($0.answer) } == [Self.reply, Self.formalAnswer])
        let d = savedPicked(try throughTheFile([entry]))
        #expect(d.chatRounds.map { trimmed($0.answer) } == [Self.reply, Self.formalAnswer])
        #expect(d.choices.map(\.text) == Self.formal && onTheLine(d))
        #expect(commits(d.handleKeyDown(k("2"))) == [Self.formal[1]])
    }

    @Test func anOldEntryWithoutVersionsLoadsAsToday() throws {
        let old = #"""
        {"entries":[
          {"question":"q","answer":"a","date":"2026-10-01T10:00:00Z"},
          {"question":"r","answer":"c","date":"2026-10-01T09:00:00Z",
           "rounds":[{"question":"r","answer":"b"},{"question":"and?","answer":"c"}]}
        ]}
        """#
        let folder = TestScratch.temporary("question-drafts-old-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("recent-questions.json")
        try Data(old.utf8).write(to: url)
        let loaded = QuestionHistory.load(from: url)
        #expect(loaded.entries.count == 2)
        #expect(loaded.entries.first?.thread == [QuestionChat.Round(question: "q", answer: "a")])
        #expect(loaded.entries.last?.thread == [QuestionChat.Round(question: "r", answer: "b"),
                                                QuestionChat.Round(question: "and?", answer: "c")])
        let c = savedPicked(loaded)
        #expect(c.choices.map(\.text) == ["a"] && commits(c.handleKeyDown(shiftReturn)) == ["a"])
        let d = savedPicked(QuestionHistory(entries: Array(loaded.entries.dropFirst())))
        #expect(d.chatRounds.map(\.answer) == ["b", "c"] && d.choices.map(\.text) == ["b", "c"])
        #expect(commits(d.handleKeyDown(shiftReturn)) == ["c"])
    }

    @Test func handoffIsUnchangedAndComesOnlyWithCommandReturn() {
        let c = asked()
        #expect(!c.showsHandoff && panel(c).handoff == nil)
        #expect(c.handleKeyDown(commandReturn).effects == [.showPanel] && c.showsHandoff && panel(c).handoff != nil)
        let copied = c.handleKeyDown(option(4)).effects
        #expect(copied.contains(.notice(c.chatMessages.copiedConversation)) && commits(copied).isEmpty && c.phase == .idle)
        let d = asked()
        followUp(d, "more formal", answer: Self.draftedFormal)
        #expect(!d.showsHandoff && d.chatRound == 2)
        type("go deeper", d)
        #expect(!d.showsHandoff)
        #expect(d.handleKeyDown(commandReturn).effects == [.showPanel] && d.showsHandoff && d.chatRound == 2)
        #expect(d.refineText == "go deeper")
        let effects = d.handleKeyDown(option(1)).effects
        let prompt = effects.compactMap { if case let .continueInClaudeCode(p) = $0 { return p } else { return nil } }.first ?? ""
        #expect(prompt.hasPrefix("**Q:** " + Self.question) && prompt.contains("**Q:** more formal"), "\(prompt)")
        #expect(prompt.hasSuffix("Let's continue this discussion.\n\ngo deeper"), "\(prompt)")
        #expect(started(effects) == nil && commits(effects).isEmpty && effects.contains(.hidePanel) && d.phase == .idle)
    }

    func input(_ text: String, letters: String? = nil, selection: String? = nil, noAI: Bool = false,
               instant: @escaping (String) -> [SearchResult] = { _ in [] },
               reminder: @escaping (String) -> ReminderDraft? = { _ in nil }) -> OneAt.Input {
        let commands = Command.builtins
        let named = letters.map { Command.palette($0, in: commands, usage: CommandUsage(), app: nil, limit: .max) } ?? []
        return OneAt.Input(text: text, letters: letters, selection: selection, commands: commands, named: named,
                           noAI: noAI, mainLanguage: .chinese, instant: instant, reminder: reminder)
    }

    func ids(_ rows: [OneAt.Action]) -> [String] { rows.map(\.id) }

    @Test func freeTextPutsAskAIFirstThenTranslateAndImprove() {
        for text in ["这家店的菜很好吃", "这个方案我觉得还可以再改改", "thank you for the gift", "please send me the report"] {
            let rows = OneAt.actions(input(text))
            #expect(rows.first == .write(.question), "\(text): \(ids(rows))")
            let next = Set(ids(Array(rows.dropFirst().prefix(2))))
            #expect(next == ["write:translate", "write:improve"], "\(text): \(ids(rows))")
            #expect(rows.filter { $0 == .write(.question) }.count == 1, "\(text): \(ids(rows))")
        }
        let other = OneAt.actions(input("thank you for the gift"))
        #expect(Array(other.prefix(3)) == [.write(.question), .write(.translate), .write(.improve)], "\(ids(other))")
        #expect(OneAt.actions(input("how do I undo a commit")).first == .write(.question))
        #expect(!OneAt.actions(input("这家店的菜很好吃", noAI: true)).contains(.write(.question)))
    }

    @Test func returnOnFreeTextAsksAndOpensTheConversation() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("thank you for the gift", c)
        #expect(c.oneAtRows.first == .write(.question), "\(ids(c.oneAtRows))")
        let effects = c.handleKeyDown(enterKey).effects
        let asked = effects.lazy.compactMap {
            if case let .startCommand(command, input, id) = $0 { return (command, input, id) } else { return nil }
        }.first
        #expect(asked?.0 == .question && asked?.1 == "thank you for the gift", "\(effects)")
        _ = c.receive(answer(Self.drafted), isFinal: true, id: asked?.2 ?? 0)
        #expect(c.isQuestionChat && c.choices.map(\.text) == Self.versions && onTheLine(c))
    }

    @Test func theInstantRulesKeepTheFirstRow() {
        let named = OneAt.actions(input("tr", letters: "tr"))
        #expect(named.first == .command(.translate), "\(ids(named))")
        let sum = OneAt.actions(input("3*7+2"))
        #expect(sum.first == .value("23"), "\(ids(sum))")
        let web = OneAt.actions(input("https://example.com/report"))
        #expect(web.first.map { if case .open = $0 { true } else { false } } == true, "\(ids(web))")
        let safari = SearchResult(name: "Safari", path: "/Applications/Safari.app")
        let app = OneAt.actions(input("safari", instant: { $0.lowercased().hasPrefix("saf") ? [safari] : [] }))
        #expect(app.first == .open(safari), "\(ids(app))")
        let documents = SearchResult(name: "Documents", path: "/Users/me/Documents", isFolder: true)
        let folder = OneAt.actions(input("documents", instant: { $0.lowercased().hasPrefix("doc") ? [documents] : [] }))
        #expect(folder.first == .open(documents), "\(ids(folder))")
        var due = DateComponents()
        (due.year, due.month, due.day, due.hour, due.minute) = (2026, 12, 11, 15, 0)
        let draft = ReminderDraft(title: "开会", due: due, hasTime: true)
        let reminder = OneAt.actions(input("明天下午3点开会", reminder: { _ in draft }))
        #expect(reminder.first == .reminder(draft), "\(ids(reminder))")
    }

    @Test func withASelectionTheOrderStays() {
        #expect(ids(OneAt.actions(input("", selection: "The report looks good")))
                == ["write:translate", "write:improve", "write:question"])
        #expect(ids(OneAt.actions(input("", selection: "这份报告写得不错")))
                == ["write:improve", "write:translate", "write:question"])
        #expect(OneAt.actions(input("改正式一点", selection: "明天见")).first == .edit)
    }

    func converse(_ c: Composer, to count: Int) {
        for n in stride(from: 2, through: count, by: 1) {
            let effects = followUp(c, "question \(n)", answer: n.isMultiple(of: 2) ? Self.draftedFormal : Self.plain)
            #expect(commits(effects).isEmpty && c.chatRound == n && c.phase == .choosing, "round \(n)")
            #expect(!c.showsHandoff && panel(c).handoff == nil, "round \(n): offered to go on elsewhere")
        }
    }

    @Test func manyRoundsWithAPlainProviderNeverOfferToGoOnElsewhere() {
        let c = asked()
        #expect(!c.questionSession)
        converse(c, to: 12)
        #expect(c.chatRounds.count == 12 && onTheLine(c))
        type("one more", c)
        let run = started(c.handleKeyDown(enterKey).effects)
        #expect(run?.0.turns.count == 12 && run?.0.turns.last?.instruction == "one more")
        _ = c.receive(answer(Self.drafted), isFinal: true, id: run?.1 ?? 0)
        #expect(c.chatRound == 13 && !c.showsHandoff && c.choices.map(\.text) == Self.versions && onTheLine(c))
        #expect(c.handleKeyDown(commandReturn).effects == [.showPanel] && c.showsHandoff && panel(c).handoff != nil)
    }

    @Test func anOldConfigWithQuestionRoundsStillLoads() throws {
        let folder = TestScratch.temporary("question-drafts-config-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        for rounds in [2, 3, 5, 10] {
            let json = #"{"questionRounds": \#(rounds), "rememberQuestions": false, "maxTokens": 1234, "questionContinueIn": ["chatgpt", "copy"]}"#
            try Data(json.utf8).write(to: url)
            let config = try Config.load(from: url)
            #expect(!config.rememberQuestions && config.maxTokens == 1234 && config.questionContinueIn == [.chatgpt, .copy],
                    "questionRounds \(rounds)")
        }
    }

    func messageText(_ message: ConverseRequest.Message) -> String { message.content.map(\.text).joined() }

    static let longRounds: [QuestionChat.Round] = (1...12).map { n in
        let question = n == 1 ? "Question 1: help me write to Bob about Friday."
            : "Question \(n): " + String(repeating: "Please also take this detail into account. ", count: 70) + "End \(n)?"
        let answer = "Start of answer \(n). " + String(repeating: "Some words of the answer. ", count: 160) + "End of answer \(n)."
        return QuestionChat.Round(question: question, answer: answer)
    }

    @Test func aConversationTooLongForTheContextSendsTheFirstQuestionAndTheLatestRoundsThatFit() throws {
        let rounds = Self.longRounds
        let earlier = Array(rounds.dropLast())
        let request = QuestionChat.request(earlier, question: rounds[11].question, config: .default)
        #expect(request.messages.count == 23)
        var kept: [Int: Int] = [:]
        for contextSize in [8192, 16384] {
            let (fitted, shortened) = QuestionChat.fit(request, provider: .apple, appleContextSize: contextSize, maxTokens: 1000)
            let messages = fitted.messages
            #expect(shortened, "\(contextSize)")
            let room = min(1000, AppleModel.answerRoom, contextSize / 3)
            let size = AppleModel.estimatedTokens(fitted.system.map(\.text).joined(separator: "\n\n"))
                + messages.reduce(0) { $0 + AppleModel.estimatedTokens(messageText($1)) }
            #expect(size + room <= contextSize, "\(contextSize): \(size) + \(room)")
            #expect(messages.count % 2 == 1 && messages.enumerated().allSatisfy { $0.element.role == ($0.offset.isMultiple(of: 2) ? "user" : "assistant") },
                    "\(contextSize): \(messages.map(\.role))")
            #expect(messages.first.map(messageText) == rounds[0].question, "\(contextSize): the first question went")
            #expect(messages.last.map(messageText) == rounds[11].question, "\(contextSize): the last question isn't whole")
            let questions = stride(from: 2, to: messages.count, by: 2).map { messageText(messages[$0]) }
            let from = 12 - questions.count
            #expect(from >= 1 && questions == rounds[from...].map(\.question), "\(contextSize): \(questions.map { $0.prefix(12) })")
            let answered = [0] + Array(min(from, 11)..<11)
            let answers = stride(from: 1, to: messages.count, by: 2).map { messageText(messages[$0]) }
            #expect(answers.count == answered.count, "\(contextSize)")
            for (answer, round) in zip(answers, answered) {
                let whole = rounds[round].answer
                #expect(answer == whole || (answer.count < whole.count && (answer.hasPrefix("Start of answer \(round + 1).")
                                                                            || answer.hasSuffix("End of answer \(round + 1)."))),
                        "\(contextSize): answer \(round + 1)")
            }
            kept[contextSize] = questions.count
        }
        let small = try #require(kept[8192]), large = try #require(kept[16384])
        #expect(small >= 2 && small < 11, "8K kept \(small) of the 11 questions after the first")
        #expect(large >= small)
    }

    func start(_ text: String) -> String { String(text.prefix { !$0.isNewline }.prefix(20)) }

    func rows(showing text: String, in model: PanelModel) -> [Int] {
        model.rows.indices.filter { model.rows[$0].text.contains(start(text)) }
    }

    func highlighted(_ c: Composer, among texts: [String]) -> String? {
        let model = panel(c)
        guard let row = model.highlighted, model.rows.indices.contains(row) else { return nil }
        return texts.first { model.rows[row].text.contains(start($0)) }
    }

    func tagged(_ c: Composer, among texts: [String]) -> (count: Int, text: String?) {
        let model = panel(c)
        guard let chat = model.chat else { return (0, nil) }
        let key = String(describing: chat.insertKey)
        #expect(key.contains("⇧⏎"), "\(key)")
        let inserts: Int? = chat.inserts
        guard let row = inserts, model.rows.indices.contains(row) else { return (0, nil) }
        return (1, texts.first { model.rows[row].text.contains(start($0)) })
    }

    func threeRounds() -> Composer {
        let c = asked()
        followUp(c, "what day is it", answer: "Thursday.")
        followUp(c, "more formal", answer: Self.draftedFormal)
        return c
    }

    @Test func theContinueLineIsTheLastLineAboveTheFooter() {
        for c in [asked(), asked(Self.plain), threeRounds()] {
            for language in ["en", "zh-Hans"] {
                let model = panel(c, language)
                #expect(model.input != nil && model.chat != nil && model.handoff == nil, "\(language): \(String(describing: model.input))")
                #expect(!model.footer.isEmpty && model.highlighted == nil, "\(language)")
            }
            let chinese = panel(c, "zh-Hans").chat.map { String(describing: $0.placeholder) } ?? ""
            #expect(chinese.contains("接着问"), "\(chinese)")
            type("make it", c)
            let typing = panel(c)
            #expect(typing.input?.text == "make it" && typing.chat != nil && typing.highlighted == nil)
        }
    }

    @Test func exactlyOneRowHasTheShiftReturnTagTheRowShiftReturnInserts() {
        let all = Self.versions + Self.formal + [Self.plain, "Thursday."]
        for (c, inserted) in [(asked(), Self.versions[0]), (asked(Self.plain), Self.plain), (threeRounds(), Self.formal[0])] {
            #expect(tagged(c, among: all).count == 1 && tagged(c, among: all).text == inserted, "\(tagged(c, among: all))")
            type("and th", c)
            #expect(tagged(c, among: all).count == 1 && tagged(c, among: all).text == inserted, "typed: \(tagged(c, among: all))")
            #expect(commits(c.handleKeyDown(shiftReturn)) == [inserted])
        }
        for arrow in [downKey, upKey] {
            let c = asked()
            _ = c.handleKeyDown(arrow)
            let row = highlighted(c, among: Self.versions)
            #expect(row != nil && tagged(c, among: all).count == 1 && tagged(c, among: all).text == row, "\(String(describing: row))")
            #expect(commits(c.handleKeyDown(shiftReturn)) == [row].compactMap { $0 })
        }
        let c = asked()
        _ = c.handleKeyDown(downKey)
        _ = c.handleKeyDown(escKey)
        #expect(onTheLine(c) && tagged(c, among: all).count == 1 && tagged(c, among: all).text == Self.versions[0])
    }

    @Test func earlierRoundsStayVisibleAsChatHistory() {
        let c = threeRounds()
        let model = panel(c)
        #expect(model.transcript)
        let texts = model.rows.map(\.text)
        for text in [Self.question, "what day is it", "more formal", Self.reply, "Thursday.", Self.formalAnswer] {
            #expect(!rows(showing: text, in: model).isEmpty, "\(text) isn't shown: \(texts)")
        }
        let earlier = Self.versions.map { rows(showing: $0, in: model) }
        #expect(earlier.allSatisfy { $0.count == 1 } && Set(earlier.joined()).count == 3, "\(texts)")
        for row in earlier.joined() {
            #expect(model.rows[row].kind == .original && model.rows[row].compact == true, "\(model.rows[row])")
        }
        let latest = Self.formal.map { rows(showing: $0, in: model) }
        #expect(latest.allSatisfy { $0.count == 1 } && Set(latest.joined()).count == 2, "\(texts)")
        #expect(latest.joined().allSatisfy { model.rows[$0].kind != .original }, "\(texts)")
        #expect((earlier.joined().max() ?? .max) < (latest.joined().min() ?? .min), "\(texts)")
        #expect(!texts.contains { $0.contains("```") }, "\(texts)")
    }

    @Test func upFromVersionOneMovesIntoTheEarlierRoundsVersions() {
        let all = Self.formal + Self.versions
        func atVersionOne() -> Composer {
            let c = asked()
            followUp(c, "more formal", answer: Self.draftedFormal)
            #expect(onTheLine(c))
            for _ in 0..<6 where highlighted(c, among: all) != Self.formal[0] { _ = c.handleKeyDown(upKey) }
            #expect(highlighted(c, among: all) == Self.formal[0])
            return c
        }
        let c = atVersionOne()
        _ = c.handleKeyDown(upKey)
        let earlier = highlighted(c, among: all)
        #expect(earlier.map(Self.versions.contains) == true, "\(String(describing: earlier))")
        #expect(tagged(c, among: all).count == 1 && tagged(c, among: all).text == earlier)
        _ = c.handleKeyDown(downKey)
        #expect(highlighted(c, among: all) == Self.formal[0])
        _ = c.handleKeyDown(upKey)
        #expect(highlighted(c, among: all) == earlier)
        #expect(commits(c.handleKeyDown(shiftReturn)) == [earlier].compactMap { $0 } && c.phase == .idle)
        let d = atVersionOne()
        var reached: Set<String> = []
        for _ in 0..<8 {
            _ = d.handleKeyDown(upKey)
            if let version = highlighted(d, among: Self.versions) { reached.insert(version) }
        }
        #expect(reached == Set(Self.versions), "\(reached)")
        _ = d.handleKeyDown(escKey)
        #expect(onTheLine(d) && d.isQuestionChat)
    }

    @Test func digitsPickOnlyTheLatestRoundsVersions() {
        let c = asked()
        followUp(c, "more formal", answer: Self.draftedFormal)
        let model = panel(c)
        let numbered = model.rows.indices.filter { row in
            let label = model.rows[row].label
            return !label.isEmpty && label.allSatisfy(\.isNumber)
        }
        #expect(numbered.map { model.rows[$0].label } == ["1", "2"], "\(model.rows.map(\.label))")
        #expect(numbered == Self.formal.compactMap { rows(showing: $0, in: model).first }, "\(model.rows.map(\.text))")
        let three = c.handleKeyDown(k("3")).effects
        #expect(!commits(three).contains(where: Self.versions.contains) && c.isQuestionChat, "\(commits(three))")
        let d = asked()
        followUp(d, "more formal", answer: Self.draftedFormal)
        for _ in 0..<8 where highlighted(d, among: Self.versions) == nil { _ = d.handleKeyDown(upKey) }
        #expect(highlighted(d, among: Self.versions) != nil)
        #expect(commits(d.handleKeyDown(k("1"))) == [Self.formal[0]])
    }

    func title(_ model: PanelModel) -> String { model.chat.map { String(describing: $0.title) } ?? "" }

    func titled(_ model: PanelModel, names name: String, round n: Int, chinese: Bool) -> Bool {
        let round = chinese ? #"第\s*\#(n)\s*轮"# : #"(^|\D)\#(n)(\D|$)"#
        return title(model).contains(name) && title(model).range(of: round, options: .regularExpression) != nil
    }

    func noMaximum(_ model: PanelModel) -> Bool {
        let placeholder = model.chat.map { String(describing: $0.placeholder) } ?? ""
        return !([title(model), placeholder, model.input?.prompt ?? ""] + model.header)
            .contains { $0.range(of: #"\d\s*/\s*\d"#, options: .regularExpression) != nil }
    }

    @Test func theTitleReadsTheAIsNameAndTheRoundWithNoMaximum() {
        let c = asked()
        #expect(title(panel(c, "zh-Hans")).contains("Claude") && !title(panel(c, "zh-Hans")).contains("轮"), "\(title(panel(c, "zh-Hans")))")
        converse(c, to: 12)
        let zh = panel(c, "zh-Hans"), en = panel(c, "en")
        #expect(titled(zh, names: "Claude", round: 12, chinese: true) && noMaximum(zh), "\(title(zh)) \(String(describing: zh.input))")
        #expect(titled(en, names: "Claude", round: 12, chinese: false) && noMaximum(en), "\(title(en)) \(String(describing: en.input))")
        var gemini = Config.default
        gemini.provider = .gemini
        gemini.modelId = "gemini-3.8-flash"
        gemini.gemini = ProviderSettings(model: "gemini-3.8-flash")
        let other = panel(c, "zh-Hans", config: gemini)
        #expect(titled(other, names: "Gemini", round: 12, chinese: true) && !title(other).contains("Claude"), "\(title(other))")
    }
}
