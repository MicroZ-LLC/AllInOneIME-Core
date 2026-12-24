import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

final class ReplyMarksModel: AppleModelBackend, Sendable {
    enum Step: Sendable {
        case answer(String)
        case cutOff(String)
        case failure(String)
        case endsWhenCancelled(String)

        var text: String {
            switch self {
            case let .answer(text), let .cutOff(text), let .failure(text), let .endsWhenCancelled(text): text
            }
        }
    }

    let availability = AppleModelAvailability.available
    let contextSize = 8192
    let supportedLanguages: Set<String> = ["en", "zh"]
    private let state: Locked<(asked: [AppleModelRequest], script: [Step])>

    init(_ script: [Step]) { state = Locked(initialState: ([], script)) }

    var requests: [AppleModelRequest] { state.withLock { $0.asked } }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        let step = state.withLock { state -> Step in
            state.asked.append(request)
            return state.script.isEmpty ? .answer("No answer was scripted.") : state.script.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                for snapshot in AppleAcceptance.snapshots(step.text, characters: 3) {
                    continuation.yield(AppleModelSnapshot(text: snapshot.text, outputTokens: 1))
                }
                switch step {
                case .answer: break
                case let .cutOff(text):
                    continuation.yield(AppleModelSnapshot(text: text, outputTokens: request.maximumResponseTokens))
                case .failure:
                    continuation.finish(throwing: AppleModelError.busy)
                case .endsWhenCancelled:
                    while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct ReplyMarksAcceptanceTests {
    static let apps = ["com.tinyspeck.slackmacgap", "com.apple.mail", "com.example.editor"]
    static let input = "<their_message>\nAre we still on for lunch?\n</their_message>"
    static let good = ["Yes, see you at noon.", "Dear Li,\n\nYes.\n---\nWei", "Can we make it one?"]
    static let wellFormed = marked(good)
    static let unmarked = "Unmarked one.\n---\nUnmarked two.\n\nUnmarked three."

    static func marked(_ replies: [String]) -> String {
        replies.map { "<reply>\($0)</reply>" }.joined(separator: "\n")
    }

    static func read(_ text: String, final: Bool = true) -> [String] {
        ReplyParser.parse(text, isFinal: final).map(\.text)
    }

    static func converter(_ model: ReplyMarksModel, redaction: RedactionSettings = RedactionSettings(enabled: false)) -> Converter {
        var config = Config.default
        config.provider = .apple
        config.redaction = redaction
        let fixed = config
        return Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model)
    }

    static func ask(_ converter: Converter, _ input: String = input, app: String? = apps[0]) async -> AppleAcceptance.Outcome {
        await AppleAcceptance.outcome(converter.generate(.reply, input: input, app: app), limit: .seconds(60))
    }

    static func updates(_ outcome: AppleAcceptance.Outcome) -> [ConversionUpdate] {
        switch outcome {
        case let .finished(updates), let .failed(_, updates): updates
        case .hung: []
        }
    }

    static func rows(_ outcome: AppleAcceptance.Outcome) -> [String]? { outcome.final?.result.versions.map(\.text) }

    static func expectNoReply(_ outcome: AppleAcceptance.Outcome, sourceLocation: SourceLocation = #_sourceLocation) {
        if case .hung = outcome { Issue.record("the answer never ended", sourceLocation: sourceLocation) }
        let shown = updates(outcome).flatMap(\.result.versions).map(\.text)
        #expect(shown.isEmpty, "rows from an answer without marks: \(shown)", sourceLocation: sourceLocation)
    }

    @Test(arguments: AppTone.allCases, [AppClass.chat, .mail, .other])
    func thePromptAsksForMarkedRepliesInEveryAppClass(_ tone: AppTone, _ appClass: AppClass) {
        let system = Prompt.replySystem(tone: tone, appClass: appClass)
        #expect(system.contains("<reply>") && system.contains("</reply>") && system.contains("3"), "\(system)")
        #expect(!system.contains("---"), "\(system)")
    }

    @Test func thePromptsVersionGoesUp() {
        #expect(Prompt.replyVersion > 3)
    }

    @Test(arguments: [AppClass.chat, .mail, .other])
    func aFollowUpGivesTheEarlierAnswerBackMarked(_ appClass: AppClass) throws {
        let answer = ConversionResult(versions: Self.good.map { CandidateLine($0) })
        let request = Prompt.replyRequest(input: Self.input, tone: .natural, appClass: appClass, config: .default,
                                          turns: [Refinement.Turn(answer: answer, instruction: "shorter")])
        #expect(request.messages.map(\.role) == ["user", "assistant", "user"])
        let earlier = try #require(request.messages.dropFirst().first).content.map(\.text).joined()
        #expect(earlier.components(separatedBy: "<reply>").count == 4 && earlier.components(separatedBy: "</reply>").count == 4, "\(earlier)")
        #expect(Self.read(earlier) == Self.good, "\(earlier)")
        let system = request.system.map(\.text).joined(separator: "\n")
        #expect(system.contains("<reply>") && !system.contains("---"), "\(system)")
    }

    @Test(arguments: [
        "<reply>A</reply>\n<reply>B</reply>\n<reply>C</reply>",
        "<reply>A</reply><reply>B</reply><reply>C</reply>",
        "<reply>\nA\n</reply>\r\n<reply>\r\nB\r\n</reply>\r\n<reply> C </reply>\r\n",
        "Here are three replies:\n\n<reply>A</reply>\n\nOption 2:\n<reply>B</reply>\n---\n3. <reply>C</reply>\n\nHope this helps!",
        "```\n<reply>A</reply>\n<reply>B</reply>\n<reply>C</reply>\n```",
        "<Reply>A</Reply>\n<REPLY >B</ reply>\n< reply >C< /reply >",
        "<reply>A</reply>\n<reply>B</reply>\n<reply>C",
        "<reply>A\n<reply>B\n<reply>C</reply>",
        "</reply>\n<reply>A</reply>\n<reply>B</reply>\n<reply>C</reply>\n</reply>",
    ])
    func onlyWhatStandsBetweenTheTagsIsARow(_ text: String) async {
        let lines = ReplyParser.parse(text, isFinal: true)
        #expect(lines == [CandidateLine("A"), CandidateLine("B"), CandidateLine("C")], "\(lines)")
        let model = ReplyMarksModel([.answer(text)])
        let outcome = await Self.ask(Self.converter(model))
        #expect(Self.rows(outcome) == ["A", "B", "C"] && model.requests.count == 1, "\(outcome), \(model.requests.count) requests")
    }

    @Test(arguments: [
        "Dear Li,\n\nThanks.\n\nBest,\nWei", "One\n---\nTwo\n***\nThree", "One\n\n\nTwo", "Two things:\n\n- a\n- b",
        "3:30 works", "I <3 you, and 2 < 3", "Type <reply_to> or <b>bold</b>", "a > b",
    ])
    func whatIsInsideAReplyStaysAsWritten(_ reply: String) {
        #expect(Self.read(Self.marked([reply, "B", "C"])) == [reply, "B", "C"])
    }

    @Test(arguments: [true, false])
    func textWithoutTagsIsNoRow(_ final: Bool) {
        for text in [Self.unmarked, "Only one", "A\n\nB\n\nC", "A\n---\nB\n---\nC", "Here are three replies:", "", "<rep"] {
            #expect(Self.read(text, final: final).isEmpty, "\(text.debugDescription): \(Self.read(text, final: final))")
        }
    }

    @Test func emptyRepliesAndTheFourthAreNoRows() {
        #expect(Self.read("<reply>A</reply><reply> \n </reply><reply>C</reply>") == ["A", "C"])
        #expect(Self.read(Self.marked(["A", "B", "C", "D", "E"])) == ["A", "B", "C"])
        #expect(Self.read(Self.marked(["A", "B", "C", "D"]), final: false) == ["A", "B", "C"])
    }

    @Test(arguments: [("<reply>", "</reply>"), ("< Reply >", "< /reply >")])
    func eachRowGrowsFromItsOpeningTagToItsClosingTag(_ open: String, _ close: String) {
        var text = "Here are three replies:\n\n", starts: [Int] = [], ends: [Int] = []
        for reply in Self.good {
            text += open
            starts.append(text.count)
            text += reply + close
            ends.append(text.count)
            text += "\n"
        }
        for length in 0...text.count {
            let lines = ReplyParser.parse(String(text.prefix(length)), isFinal: false).filter { !$0.text.isEmpty }
            let expected = Self.good.indices.filter { starts[$0] < length }.map { index in
                let arrived = String(Self.good[index].prefix(length - starts[index]))
                return CandidateLine(arrived.trimmingCharacters(in: .whitespacesAndNewlines), isComplete: ends[index] <= length)
            }
            let shown = lines.map { CandidateLine($0.text.trimmingCharacters(in: .whitespacesAndNewlines), isComplete: $0.isComplete) }
            #expect(shown == expected, "after \(String(text.prefix(length)).debugDescription)")
        }
    }

    @Test(arguments: ["<", "</", "< /", "</re", "</reply", "</reply ", "<rep", "<Reply"])
    func aHalfArrivedTagIsNeverShown(_ half: String) {
        #expect(ReplyParser.parse("<reply>A" + half, isFinal: false) == [CandidateLine("A", isComplete: false)])
        #expect(Self.read("<reply>A</reply>\n" + half, final: false) == ["A"])
        #expect(Self.read(half, final: false).isEmpty)
    }

    @Test func aLessThanSignThatStartsNoTagIsShownAsItArrives() {
        #expect(Self.read("<reply>I <3 you", final: false) == ["I <3 you"])
        #expect(Self.read("<reply>2 < 3 is", final: false) == ["2 < 3 is"])
    }

    @Test func anOpeningTagClosesTheReplyBeforeItWhileItArrives() {
        #expect(ReplyParser.parse("<reply>A\n<reply>B", isFinal: false) == [CandidateLine("A"), CandidateLine("B", isComplete: false)])
    }

    @Test(arguments: apps)
    func everyAppReadsTheSameAnswerTheSameWay(_ app: String) async {
        let model = ReplyMarksModel([.answer(Self.wellFormed)])
        let outcome = await Self.ask(Self.converter(model), app: app)
        #expect(Self.rows(outcome) == Self.good, "\(outcome)")
        #expect(outcome.final?.result.versions.allSatisfy { $0.isComplete } == true && model.requests.count == 1)
    }

    static let malformed = [unmarked, "A\n\nB\n\nC", "", marked(["Old one", "Old two"]), marked(["Old one", "Old two", "Old three", "Old four"]),
                            "<reply>Old one</reply><reply></reply><reply>Old three</reply>"]

    @Test(arguments: malformed, apps)
    func anAnswerNotWellFormedIsAskedForAgainOnceWithTheSameInput(_ first: String, _ app: String) async {
        let model = ReplyMarksModel([.answer(first), .answer(Self.wellFormed)])
        let converter = Self.converter(model)
        let outcome = await Self.ask(converter, app: app)
        let requests = model.requests
        #expect(requests.count == 2, "\(requests.count) requests")
        #expect(requests.first?.prompt == requests.last?.prompt && requests.first?.prompt.contains("still on for lunch") == true)
        #expect(Self.rows(outcome) == Self.good, "\(outcome)")
        #expect(Self.updates(outcome).filter(\.isFinal).count == 1, "one final answer")
        let shown = Self.updates(outcome).flatMap(\.result.versions).map(\.text)
        #expect(!shown.contains { $0.contains("Unmarked") || $0.contains("<") }, "\(shown)")
        let again = await Self.ask(converter, app: app)
        #expect(again.final?.fromCache == true && Self.rows(again) == Self.good, "a well-formed second answer is kept: \(again)")
        #expect(model.requests.count == 2)
    }

    @Test(arguments: [
        ([marked(["One", "Two"]), marked(["Three"])], ["One", "Two"]),
        ([marked(["One"]), marked(["Two", "Three"])], ["Two", "Three"]),
        ([marked(["One"]), unmarked], ["One"]),
        ([unmarked, marked(["One"])], ["One"]),
        ([marked(["One", "Two"]), TagOnlyAnswerAcceptanceTests.ownersTags], ["One", "Two"]),
        ([TagOnlyAnswerAcceptanceTests.ownersTags, marked(["One"])], ["One"]),
    ])
    func theAnswerWithMoreMarkedRepliesWinsAfterTwoRequestsAndIsNotKept(_ answers: [String], _ expected: [String]) async {
        let model = ReplyMarksModel((answers + answers).map { .answer($0) })
        let converter = Self.converter(model)
        for asked in 1...2 {
            let outcome = await Self.ask(converter)
            #expect(Self.rows(outcome) == expected && outcome.final?.fromCache == false, "\(outcome)")
            #expect(Self.updates(outcome).filter(\.isFinal).count == 1, "one final answer")
            #expect(model.requests.count == 2 * asked, "\(model.requests.count) requests after asking \(asked) times")
        }
    }

    @Test(arguments: [[unmarked, unmarked], [unmarked, ""], [TagOnlyAnswerAcceptanceTests.ownersTags, unmarked],
                      [unmarked, TagOnlyAnswerAcceptanceTests.ownersTags]])
    func withNoMarkedReplyInEitherThereIsNoRowAndNothingIsKept(_ answers: [String]) async {
        let model = ReplyMarksModel((answers + answers).map { .answer($0) })
        let converter = Self.converter(model)
        for asked in 1...2 {
            Self.expectNoReply(await Self.ask(converter))
            #expect(model.requests.count == 2 * asked, "\(model.requests.count) requests after asking \(asked) times")
        }
    }

    @Test(arguments: TagOnlyAnswerAcceptanceTests.Backend.allCases)
    func withNoMarkedReplyInEitherTheUserSeesAnError(_ backend: TagOnlyAnswerAcceptanceTests.Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = TagOnlyAnswerAcceptanceTests.Rig(backend)
            rig.script(Self.unmarked, Self.unmarked)
            try #require(rig.reply(to: "Are we still on for lunch?"), "the premise: the message attached: \(rig.panelText)")
            #expect(rig.fails(), "no failure shown: \(rig.panelText)")
            #expect(rig.requests == 2, "requests: \(rig.requests)")
            TagOnlyAnswerAcceptanceTests.expectNeverShownOrInserted(rig, ["Unmarked"])
        }
    }

    @Test func aWellFormedAnswerIsKept() async {
        let model = ReplyMarksModel([.answer(Self.wellFormed)])
        let converter = Self.converter(model)
        #expect(Self.rows(await Self.ask(converter)) == Self.good)
        let again = await Self.ask(converter)
        #expect(again.final?.fromCache == true && Self.rows(again) == Self.good && model.requests.count == 1, "\(again)")
    }

    @Test(arguments: [("<reply>One</reply>\n<reply>Two</reply>\n<reply>Cut he", ["One", "Two"]), ("<reply>One\n<reply>Cut he", ["One"]),
                      ("<reply>Cut he", []), ("Unmarked, cut he", [])])
    func anAnswerCutOffAtTheLimitGivesItsClosedRepliesAndIsNotAskedForAgain(_ text: String, _ expected: [String]) async {
        let model = ReplyMarksModel([.cutOff(text), .cutOff(text)])
        let converter = Self.converter(model)
        for asked in 1...2 {
            let outcome = await Self.ask(converter)
            #expect((Self.rows(outcome) ?? []) == expected, "\(outcome)")
            #expect(outcome.final?.fromCache != true && model.requests.count == asked, "\(model.requests.count) requests")
        }
    }

    @Test func aFailedRequestIsNotAskedForAgain() async {
        let model = ReplyMarksModel([.failure("<reply>One</reply>\nUnmarked"), .answer(Self.wellFormed)])
        let outcome = await Self.ask(Self.converter(model))
        #expect(outcome.error as? AppleModelError == .busy, "\(outcome)")
        #expect(model.requests.count == 1, "\(model.requests.count) requests")
    }

    @Test func aCancelledTaskAsksNothingAgain() async {
        let model = ReplyMarksModel([.endsWhenCancelled("<reply>One</reply>\nUnmarked"), .answer(Self.wellFormed)])
        let stream = Self.converter(model).generate(.reply, input: Self.input, app: Self.apps[0])
        let arrived = Locked(initialState: false)
        let task = Task {
            for try await _ in stream { arrived.withLock { $0 = true } }
        }
        #expect(await Timing.eventually { arrived.withLock { $0 } }, "nothing arrived")
        task.cancel()
        _ = await task.result
        try? await Task.sleep(for: .milliseconds(300))
        #expect(model.requests.count == 1, "\(model.requests.count) requests")
    }

    @Test(arguments: [
        ([unmarked, marked(["Mail [EMAIL_1].", "Call [ITEM_1].", "OK."])], ["Mail ann@example.com.", "Call Falcon.", "OK."]),
        ([marked(["Mail [EMAIL_1].", "Call [ITEM_1]."]), unmarked], ["Mail ann@example.com.", "Call Falcon."]),
    ])
    func theSecondRequestHidesWhatTheFirstDidAndItsRowsAreRestored(_ answers: [String], _ expected: [String]) async throws {
        let model = ReplyMarksModel(answers.map { .answer($0) })
        let converter = Self.converter(model, redaction: RedactionSettings(enabled: true, customWords: ["Falcon"]))
        let outcome = await Self.ask(converter, "<their_message>\nIs ann@example.com on Falcon?\n</their_message>")
        #expect(Self.rows(outcome) == expected, "\(outcome)")
        #expect(outcome.final?.hidden == 2)
        #expect(model.requests.count == 2, "\(model.requests.count) requests")
        let (first, second) = (try #require(model.requests.first), try #require(model.requests.last))
        #expect(first.prompt == second.prompt && first.examples == second.examples, "\(first.prompt)\n\(second.prompt)")
        #expect(first.prompt.contains("[EMAIL_1]") && first.prompt.contains("[ITEM_1]"), "\(first.prompt)")
        for request in [first, second] {
            let sent = request.instructions + request.prompt
            #expect(!sent.contains("ann@example.com") && !sent.contains("Falcon"), "\(request.prompt)")
        }
    }
}
