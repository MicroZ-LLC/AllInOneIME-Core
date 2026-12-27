import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AgentReturnsSessionAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic

    static let slack = AgentReturnsDesk.slack
    static let ann = AgentReturnsDesk.ann.place
    static let question = "why did the build fail"
    static let otherApps = ["com.tencent.xinWeChat", "com.microsoft.teams2", "com.electron.lark", "com.google.Chrome", "com.apple.MobileSMS",
                            "com.hnc.Discord", "com.apple.Notes", "com.example.editor"]

    struct Failing: Error {}

    final class Asked: Sendable {
        private let state = Locked(initialState: (prompts: [String](), ids: [String]()))
        var prompts: [String] { state.withLock { $0.prompts } }
        var ids: [String] { state.withLock { $0.ids } }
        func prompt(_ text: String) { state.withLock { $0.prompts.append(text) } }
        func id(_ id: String) { state.withLock { $0.ids.append(id) } }
    }

    final class Shell {
        let asked = Asked()
        let rig: KRRig
        var places: [AgentPlace] = []
        var terminalPrompts: [String] = []
        var inTerminal: Int { terminalPrompts.count }

        init(app: String, inBackground: Bool = true, starts: Bool = true, holdsBoxes: Bool = true, redaction: RedactionSettings? = nil) {
            let world = KRWorld(language: "en")
            world.config.claudeInBackground = inBackground
            if let redaction { world.config.redaction = redaction }
            rig = KRRig(world, app: app)
            let asked = asked
            rig.host.session.services.startAgent = { prompt in
                asked.prompt(prompt)
                guard starts else { throw Failing() }
                return "5e6f7a8b"
            }
            let kept: @Sendable (String) -> Void = { asked.id($0) }
            rig.host.session.services.keepAgentPlace = { [unowned self] place in
                places.append(place)
                return holdsBoxes ? kept : nil
            }
            rig.host.session.services.runInTerminal = { [unowned self] _, prompt in terminalPrompts.append(prompt) }
        }

        var host: FakeHost { rig.host }
        var told: [String] { host.noticesElsewhere + [host.noticeAlone].compactMap { $0 } }

        func ask(_ question: String, in place: FieldPlace?) {
            host.type("@agent \(question)")
            host.fieldTold(FieldTicket(element: 1, place: place))
            host.press(FakeHost.enter)
        }

        func theBoxIsUntouched(sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.document.isEmpty && host.typedOut.isEmpty && host.copied.isEmpty, sourceLocation: sourceLocation)
            #expect(!host.composer.isComposing && host.preedit.isEmpty, sourceLocation: sourceLocation)
        }
    }

    static func sent(asking text: String = question, from app: String, in place: FieldPlace? = ann,
                     redaction: RedactionSettings? = nil) throws -> String {
        let shell = Shell(app: app, redaction: redaction)
        shell.ask(text, in: place)
        #expect(shell.host.settle { !shell.asked.prompts.isEmpty }, "nothing asked in \(app)")
        return try #require(shell.asked.prompts.first)
    }

    static func paragraph(behind text: String, in prompt: String) throws -> String {
        try #require(prompt.hasPrefix(text + "\n\n"), "not the question, then an empty line: \(prompt.debugDescription)")
        let paragraph = String(prompt.dropFirst(text.count + 2))
        #expect(!paragraph.isEmpty && paragraph == paragraph.trimmingCharacters(in: .whitespacesAndNewlines), "\(paragraph.debugDescription)")
        #expect(!paragraph.contains("\n\n"), "more than one paragraph: \(paragraph.debugDescription)")
        return paragraph
    }

    static func paragraphElsewhere() throws -> String {
        try paragraph(behind: question, in: sent(from: "com.apple.Notes"))
    }

    @Test func askingInSlackRunsInTheBackgroundAndKeepsTheBox() throws {
        let shell = Shell(app: Self.slack)
        shell.ask(Self.question, in: Self.ann)
        #expect(shell.host.settle { !shell.asked.ids.isEmpty })
        #expect(shell.asked.prompts.count == 1 && shell.asked.prompts.first?.hasPrefix(Self.question) == true)
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
        #expect(shell.asked.ids == ["5e6f7a8b"] && shell.places == [place])
        #expect(!shell.told.isEmpty, "the user is told that it started")
        #expect(shell.inTerminal == 0)
        shell.theBoxIsUntouched()
    }

    @Test func aTaskThatDoesNotStartIsToldAndNotKept() {
        let shell = Shell(app: Self.slack, starts: false)
        shell.ask(Self.question, in: Self.ann)
        let before = shell.told
        #expect(shell.host.settle { !shell.asked.prompts.isEmpty && !shell.told.isEmpty && shell.told != before }, "\(before), then \(shell.told)")
        #expect(shell.asked.ids.isEmpty)
        shell.theBoxIsUntouched()
    }

    @Test(arguments: otherApps)
    func everyOtherAppAsksForTextThatCanGoInAndKeepsNoPlace(app: String) throws {
        #expect(AgentPlace(app: app, place: Self.ann) == nil)
        let shell = Shell(app: app)
        shell.ask(Self.question, in: Self.ann)
        #expect(shell.host.settle { !shell.asked.prompts.isEmpty })
        #expect(shell.asked.prompts.count == 1 && shell.places.isEmpty && shell.asked.ids.isEmpty)
        let paragraph = try Self.paragraph(behind: Self.question, in: #require(shell.asked.prompts.first))
        for words in ["text field", "only", "Markdown", "as usual"] {
            #expect(paragraph.contains(words), "\(words) isn't in \(paragraph)")
        }
    }

    @Test(arguments: [nil, FieldPlace(), FieldPlace(window: ann.window), FieldPlace(window: "", label: "")])
    func slackAsksLikeEveryOtherAppWhereTheBoxCannotBeTold(place: FieldPlace?) throws {
        let shell = Shell(app: Self.slack)
        shell.ask(Self.question, in: place)
        #expect(shell.host.settle { !shell.asked.prompts.isEmpty })
        #expect(try shell.asked.prompts == [Self.question + "\n\n" + Self.paragraphElsewhere()] && shell.places.isEmpty)
    }

    @Test func slackAsksLikeEveryOtherAppWhereTheBoxCannotBeHeld() throws {
        let shell = Shell(app: Self.slack, holdsBoxes: false)
        shell.ask(Self.question, in: Self.ann)
        #expect(shell.host.settle { !shell.asked.prompts.isEmpty })
        #expect(try shell.asked.prompts == [Self.question + "\n\n" + Self.paragraphElsewhere()] && shell.asked.ids.isEmpty)
    }

    @Test func anAgentInTheTerminalPutsNothingBack() {
        let shell = Shell(app: Self.slack, inBackground: false)
        shell.ask(Self.question, in: Self.ann)
        #expect(shell.host.settle { shell.inTerminal == 1 })
        #expect(shell.asked.prompts.isEmpty && shell.places.isEmpty)
    }

    @Test func slackSendsTheSameQuestionAsEveryOtherApp() throws {
        let question = "is the key AKIAIOSFODNN7EXAMPLE still in use"
        let (inSlack, elsewhere) = (Shell(app: Self.slack), Shell(app: "com.apple.Notes"))
        for shell in [inSlack, elsewhere] {
            shell.ask(question, in: Self.ann)
            #expect(shell.host.settle { !shell.asked.prompts.isEmpty })
        }
        let (slack, notes) = try (#require(inSlack.asked.prompts.first), #require(elsewhere.asked.prompts.first))
        let gap = try #require(notes.range(of: "\n\n", options: .backwards), "no paragraph behind the question: \(notes)")
        #expect(slack.hasPrefix(notes[..<gap.upperBound]), "\(slack) isn't \(notes) up to its paragraph")
    }

    static let results = ["It broke at noon.", "First.\n\nSecond.", "会议十点开始", "Done 👍"]

    private func typist(_ field: Magic.Field, _ trigger: String, holding result: String) throws -> (Box.Typist, asks: [Box.Ask]) {
        let typist = try Box.typist(field, trigger: trigger, in: .browser)
        Box.answer(0, try Box.asked(by: .focus, in: typist), in: typist)
        typist.host.send(.passwordField(false, focus: typist.host.session.fieldSession))
        let (reads, outputs) = (typist.host.caretOffsetReads.count, typist.host.outputs.count)
        typist.host.document = result
        typist.host.send(.textPutInWithoutKey)
        for output in typist.host.outputs.dropFirst(outputs) {
            switch output {
            case .commit, .commitAfterKey, .replace, .typeOut, .copy: Issue.record("telling it wrote something: \(output)")
            default: break
            }
        }
        #expect(typist.host.document == result)
        return (typist, Array(typist.host.caretOffsetReads.dropFirst(reads)))
    }

    @Test(arguments: Box.reads, results)
    func behindTheResultTheMagicKeyTypesItself(field: Magic.Field, result: String) throws {
        for trigger in Magic.allTriggers {
            for answered in [true, false] {
                let (typist, asks) = try typist(field, trigger, holding: result)
                if answered, let ask = asks.last { Box.answer(nil, ask, in: typist) }
                typist.magicKey()
                Box.expect(opens: false, typist, trigger, over: result, "\(field), answered \(answered)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.inTheField)
    func onceTheResultIsSentTheMagicKeyOpensItsList(field: Magic.Field, way: Box.Way) throws {
        for trigger in Magic.allTriggers {
            for tellsTheOldText in [true, false] {
                let (typist, asks) = try typist(field, trigger, holding: Self.results[0])
                if let ask = asks.last { Box.answer(nil, ask, in: typist) }
                let sent = try Box.asked(by: way, in: typist)
                if !tellsTheOldText { typist.host.document = "" }
                Box.answer(0, sent, in: typist)
                typist.magicKey()
                Box.expect(opens: true, typist, trigger, over: tellsTheOldText ? Self.results[0] : "", "\(field), \(way.rawValue)")
            }
        }
    }

    @Test func aResultThatGoesInWhileACommandIsTypedLeavesTheCommand() {
        let shell = Shell(app: Self.slack)
        shell.host.type("@improve see you")
        shell.host.send(.textPutInWithoutKey)
        #expect(shell.host.composer.draft == "@improve see you" && shell.host.preedit.contains("see you"))
        shell.host.type(" at 3")
        #expect(shell.host.composer.draft == "@improve see you at 3", "\(shell.host.composer.draft)")
    }

    static let caretBoxes: [(result: String, box: String)] = results.flatMap { result in
        ["", "\n", "\n\u{FEFF}"].map { (result, result + $0) }
    }

    static let annsPane = AgentReturnsDesk.ann.pane

    private func box(_ text: String?, _ selected: Range<Int>?, place: FieldPlace = ann, pane: AgentPane = annsPane,
                     inFront: Bool = true) -> AgentField {
        AgentField(app: Self.slack, place: place, pane: pane, text: text, inFront: inFront, selected: selected)
    }

    @Test(arguments: caretBoxes)
    func whatIsTypedNextGoesBehindTheResult(result: String, box told: String) throws {
        for inFront in [true, false] {
            let before = box("\n", 0..<0, inFront: inFront)
            guard case let .to(caret) = box(told, 0..<0, inFront: inFront).caretMove(sincePutIn: before) else {
                Issue.record("the caret stays in front of \(result)")
                continue
            }
            let typed = (told as NSString).replacingCharacters(in: NSRange(location: caret, length: 0), with: "!")
            #expect(typed.hasPrefix(result + "!"), "\(typed.debugDescription)")
            #expect(box(told, caret..<caret, inFront: inFront).caretMove(sincePutIn: before) == .stays, "moved once, then settled")
        }
    }

    @Test func aCaretTheUserMovedStays() {
        let before = box("\n", 0..<0)
        let result = Self.results[0]
        for selected in [3..<3, 2..<5, 0..<result.utf16.count, result.utf16.count..<result.utf16.count] {
            #expect(box(result, selected).caretMove(sincePutIn: before) == .stays, "\(selected)")
        }
        #expect(box("So: " + result, 4..<4).caretMove(sincePutIn: before) == .stays, "they typed in front of it")
        #expect(box(result, 0..<0, place: AgentReturnsDesk.plans.place).caretMove(sincePutIn: before) == .stays, "another conversation")
        for unread in [box(nil, 0..<0), box("\n", 0..<0), box(result, nil)] {
            if case .to = unread.caretMove(sincePutIn: before) { Issue.record("moved without knowing where: \(unread)") }
        }
    }

    @Test(arguments: AgentReturnsDesk.titles)
    func theCaretGoesBehindTheResultWhateverTheTitleSaysByThen(title: String) {
        let now = box(Self.results[0], 0..<0, place: AgentReturnsDesk.ann.place(titled: title))
        #expect(now.caretMove(sincePutIn: box("\n", 0..<0)) == .to(Self.results[0].utf16.count))
    }

    static let notTheSame: [(AgentPane, AgentPane)] = [(annsPane, .unknown), (.unknown, annsPane), (.unknown, .unknown),
                                                       (annsPane, AgentReturnsDesk.secondAnn.pane), (annsPane, AgentReturnsDesk.annElsewhere.pane),
                                                       (annsPane, AgentReturnsDesk.plansThread.pane)]

    @Test(arguments: notTheSame)
    func theCaretStaysWhereTheConversationIsNotToldToBeTheSame(whenPut: AgentPane, now: AgentPane) {
        let before = box("\n", 0..<0, pane: whenPut)
        for inFront in [true, false] {
            #expect(box(Self.results[0], 0..<0, pane: now, inFront: inFront).caretMove(sincePutIn: before) == .stays)
        }
    }
}
