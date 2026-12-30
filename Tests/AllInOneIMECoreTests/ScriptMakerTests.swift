import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

final class ScriptedAI: Sendable {
    private let state: Locked<(answers: [String], asked: [[ConverseRequest.Message]])>

    init(_ answers: [String]) { state = Locked(initialState: (answers, [])) }

    var asked: [[ConverseRequest.Message]] { state.withLock { $0.asked } }

    func answer(_ messages: [ConverseRequest.Message]) throws -> String {
        try state.withLock { state in
            state.asked.append(messages)
            guard !state.answers.isEmpty else { throw URLError(.badServerResponse) }
            return state.answers.removeFirst()
        }
    }
}

enum MadeScript {
    static func answer(
        _ body: String, name: String = "shout", hosts: String = "[]", tries: String = "[]", extra: String = ""
    ) -> String {
        """
        {"name": "\(name)", "title": {"en": "Shout", "zh": "大写"}, "icon": "textformat", "hosts": \(hosts), "tries": \(tries)\(extra)}
        ```js
        function run(input, context) { \(body) }
        ```
        """
    }

    static let idea = ScriptIdea(wish: "把字母变大写", typed: "hello", wanted: "HELLO")

    static func maker(_ ai: ScriptedAI, runs: Locked<[String]> = Locked(initialState: [])) -> ScriptMaker {
        ScriptMaker(
            ask: { try ai.answer($0) },
            run: { draft, input in
                runs.withLock { $0.append(input) }
                do {
                    return try PluginScript.evaluate(source: draft.source, input: input, fetcher: StubFetcher())
                } catch {
                    throw CommandRunner.RunError.failed(status: 1, message: (error as? LocalizedError)?.errorDescription ?? "\(error)")
                }
            })
    }
}

@Suite(.enabled(if: Available.javaScript)) struct ScriptMakerTests {
    func ready(_ outcome: ScriptMaker.Outcome) throws -> ScriptMaker.Ready {
        guard case let .ready(ready) = outcome else { throw URLError(.unknown) }
        return ready
    }

    @Test func aScriptThatGivesTheExampleIsReadyAtOnce() async throws {
        let ai = ScriptedAI([MadeScript.answer("return input.toUpperCase();", tries: #"["a b", "c"]"#)])
        let steps = Locked(initialState: [ScriptMaker.Step]())
        let made = try ready(
            try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea)) { step in steps.withLock { $0.append(step) } })
        #expect(made.matches)
        #expect(made.example == .init(typed: "hello", result: "HELLO"))
        #expect(made.others == [.init(typed: "a b", result: "A B"), .init(typed: "c", result: "C")])
        #expect(made.draft.name == "shout")
        #expect(made.draft.manifest.icon == "textformat")
        #expect(steps.withLock { $0 } == [.writing, .trying])
        #expect(ai.asked.count == 1)
    }

    @Test func aWrongResultIsSentBackAndFixed() async throws {
        let ai = ScriptedAI([MadeScript.answer("return input;"), MadeScript.answer("return input.toUpperCase();")])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea)))
        #expect(made.example.result == "HELLO")
        let second = try #require(ai.asked.last)
        #expect(second.map(\.role) == ["user", "assistant", "user"])
        #expect(second[1].content[0].text.contains("return input;"))
        #expect(second[2].content[0].text.contains("the script returned: hello"))
    }

    @Test func aCrashOnAnotherInputIsSentBack() async throws {
        let ai = ScriptedAI([
            MadeScript.answer("if (input === 'x') { return missing; } return input.toUpperCase();", tries: #"["x"]"#),
            MadeScript.answer("return input.toUpperCase();", tries: #"["x"]"#),
        ])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea)))
        #expect(made.others == [.init(typed: "x", result: "X")])
        #expect(try #require(ai.asked.last?.last?.content[0].text).contains("missing"))
    }

    @Test func aFriendlyRefusalOfAnotherInputIsFine() async throws {
        let ai = ScriptedAI([
            MadeScript.answer("if (input === '1') throw new Error('Type a word'); return input.toUpperCase();", tries: #"["1"]"#)
        ])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea)))
        #expect(made.others.isEmpty)
        #expect(made.refused == [.init(typed: "1", result: "Type a word")])
        #expect(ai.asked.count == 1)
    }

    @Test func aDifferenceTheAIStandsByIsShownAsOne() async throws {
        let ai = ScriptedAI([MadeScript.answer("return input + '!';"), #"{"keep": true}"#])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea)))
        #expect(!made.matches)
        #expect(made.example.result == "hello!")
    }

    @Test func itStopsAfterThreeAnswers() async throws {
        let ai = ScriptedAI(Array(repeating: MadeScript.answer("return input;"), count: 5))
        await #expect(throws: ScriptMaker.Failure.notRight("hello")) {
            try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea))
        }
        #expect(ai.asked.count == ScriptMaker.mostAnswers)
        let chatty = ScriptedAI(Array(repeating: "Sure! Here you go.", count: 5))
        await #expect(throws: ScriptMaker.Failure.unreadable) {
            try await MadeScript.maker(chatty).make(.init(idea: MadeScript.idea))
        }
        #expect(chatty.asked.count == ScriptMaker.mostAnswers)
    }

    @Test func whatAScriptCannotDoIsSaid() async throws {
        let ai = ScriptedAI([#"{"cannot": "脚本不能发邮件"}"#])
        await #expect(throws: ScriptMaker.Failure.cannot("脚本不能发邮件")) {
            try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea))
        }
    }

    @Test func aScriptWithAHostDoesNotRunUntilItIsAllowed() async throws {
        let body = "const r = fetch(['https://api.example.com/x']); return input.toUpperCase();"
        let ai = ScriptedAI([MadeScript.answer(body, hosts: #"["api.example.com"]"#)])
        let runs = Locked(initialState: [String]())
        let maker = MadeScript.maker(ai, runs: runs)
        let work = ScriptMaker.Work(idea: MadeScript.idea)
        guard case let .needsNetwork(draft) = try await maker.make(work) else {
            Issue.record("it ran before it was allowed")
            return
        }
        #expect(draft.hosts == ["api.example.com"])
        #expect(runs.withLock { $0 }.isEmpty)
        let made = try ready(try await maker.proceed(with: draft, work))
        #expect(made.example.result == "HELLO")
        #expect(ai.asked.count == 1)
    }

    @Test func aFixThatAddsAHostAsksAgain() async throws {
        let ai = ScriptedAI([
            MadeScript.answer("fetch('https://a.example.com/'); return input;", hosts: #"["a.example.com"]"#),
            MadeScript.answer("fetch('https://b.example.com/'); return input.toUpperCase();", hosts: #"["b.example.com"]"#),
        ])
        let maker = MadeScript.maker(ai), work = ScriptMaker.Work(idea: MadeScript.idea)
        guard case let .needsNetwork(first) = try await maker.make(work),
            case let .needsNetwork(second) = try await maker.proceed(with: first, work)
        else {
            Issue.record("a host ran without being allowed")
            return
        }
        #expect(second.hosts == ["b.example.com"])
    }

    @Test func aTakenNameGetsANumber() async throws {
        let ai = ScriptedAI([MadeScript.answer("return input.toUpperCase();")])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea, taken: ["shout", "shout2"])))
        #expect(made.draft.name == "shout3")
        let long = String(repeating: "a", count: 24)
        let draft = ScriptDraft(manifest: PluginManifest(name: long, version: "1.0.0", type: .script), source: "")
        #expect(PluginLibrary.isValidName(draft.renamed(avoiding: [long]).name))
    }

    @Test func aChangeKeepsTheNameAndIsNotHeldToTheOldExample() async throws {
        let first = try ready(try await MadeScript.maker(ScriptedAI([MadeScript.answer("return input.toUpperCase();")])).make(.init(idea: MadeScript.idea)))
        let ai = ScriptedAI([MadeScript.answer("return input.toUpperCase() + '!';", name: "other")])
        let work = ScriptMaker.Work(idea: MadeScript.idea, change: "后面加感叹号", current: first.draft, taken: ["shout"])
        let changed = try ready(try await MadeScript.maker(ai).make(work))
        #expect(changed.draft.name == "shout")
        #expect(changed.example.result == "HELLO!")
        #expect(changed.matches)
        #expect(ai.asked.first?.count == 3)
        #expect(ai.asked.first?.last?.content[0].text.contains("后面加感叹号") == true)
    }

    @Test func everyHeldExampleComesOutRightBeforeTheScriptIsShown() async throws {
        let ai = ScriptedAI([
            MadeScript.answer("return input.toUpperCase();"),
            MadeScript.answer("return input === 'x' ? 'ten' : input.toUpperCase();"),
        ])
        let checks = [ScriptCheck(typed: " x ", wanted: "ten"), ScriptCheck(typed: "b", wanted: "B")]
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea, checks: checks)))
        #expect(made.matches && made.failing.isEmpty)
        #expect(ai.asked.count == 2)
        #expect(try #require(ai.asked.first?.first?.content[0].text).contains("I type: x\nI get: ten"))
        let feedback = try #require(ai.asked.last?.last?.content[0].text)
        #expect(feedback.contains("For \"x\" the script returned: X\nI wanted: ten"))
        #expect(!feedback.contains("For \"b\""))
    }

    @Test func markedExamplesAloneAreEnoughToAskForAFix() async throws {
        let first = try ready(try await MadeScript.maker(ScriptedAI([MadeScript.answer("return input.toUpperCase();")])).make(.init(idea: MadeScript.idea)))
        let ai = ScriptedAI([MadeScript.answer("return input === 'x' ? 'ten' : input.toUpperCase();", name: "other")])
        let work = ScriptMaker.Work(idea: MadeScript.idea, current: first.draft, checks: [.init(typed: "x", wanted: "ten")])
        let fixed = try ready(try await MadeScript.maker(ai).make(work))
        #expect(fixed.draft.name == "shout" && fixed.matches)
        #expect(ai.asked.first?.count == 3)
        #expect(try #require(ai.asked.first?.last?.content[0].text).contains("I get: ten"))
    }

    @Test func aHeldExampleTheScriptRefusesIsSentBack() async throws {
        let ai = ScriptedAI([
            MadeScript.answer("if (input === '1') throw new Error('Type a word'); return input.toUpperCase();"),
            MadeScript.answer("return input.toUpperCase();"),
        ])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea, checks: [.init(typed: "1", wanted: "1")])))
        #expect(made.matches)
        #expect(try #require(ai.asked.last?.last?.content[0].text).contains("Type a word"))
    }

    @Test func anInputMarkedToBeRefusedIsHeldToo() async throws {
        let ai = ScriptedAI([
            MadeScript.answer("return input.toUpperCase();"),
            MadeScript.answer("if (input === '1') throw new Error('Type a word'); return input.toUpperCase();"),
        ])
        let made = try ready(try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea, checks: [.refusal(of: "1")])))
        #expect(made.matches && ai.asked.count == 2)
        #expect(try #require(ai.asked.last?.last?.content[0].text).contains("I wanted: an error"))
    }

    @Test func aTrialOfOneInputAsksNoAI() async throws {
        let first = try ready(try await MadeScript.maker(ScriptedAI([MadeScript.answer("return input.toUpperCase();")])).make(.init(idea: MadeScript.idea)))
        let ai = ScriptedAI([])
        #expect(try await MadeScript.maker(ai).trial(first.draft, " abc ") == .init(typed: "abc", result: "ABC"))
        #expect(ai.asked.isEmpty)
    }

    @Test func tooManyOrHalfFilledExamplesAreNotSent() async throws {
        let ai = ScriptedAI([]), maker = MadeScript.maker(ai)
        let many = Array(repeating: ScriptCheck(typed: "a", wanted: "A"), count: ScriptCheck.most + 1)
        await #expect(throws: ScriptIdea.Problem.tooManyChecks) { try await maker.make(.init(idea: MadeScript.idea, checks: many)) }
        await #expect(throws: ScriptIdea.Problem.empty) {
            try await maker.make(.init(idea: MadeScript.idea, checks: [.init(typed: "a", wanted: " ")]))
        }
        #expect(ai.asked.isEmpty)
    }

    @Test func emptyAndLongIdeasAreNotSent() async throws {
        let ai = ScriptedAI([])
        let maker = MadeScript.maker(ai)
        await #expect(throws: ScriptIdea.Problem.empty) {
            try await maker.make(.init(idea: ScriptIdea(wish: "x", typed: " ", wanted: "y")))
        }
        await #expect(throws: ScriptIdea.Problem.tooLong) {
            try await maker.make(.init(idea: ScriptIdea(wish: String(repeating: "x", count: 501), typed: "a", wanted: "b")))
        }
        #expect(ai.asked.isEmpty)
    }

    @Test func aHashCanBeTheExample() async throws {
        let hash = "5d41402abc4b2a76b9719d911017c592"
        let ai = ScriptedAI([MadeScript.answer("return input === 'hello' ? '\(hash)' : '';")])
        let idea = ScriptIdea(wish: "MD5", typed: "hello", wanted: hash)
        #expect(try ready(try await MadeScript.maker(ai).make(.init(idea: idea))).matches)
    }

    @Test func anUnreadableAnswerToAChangeIsRetriedWithTheScript() async throws {
        guard case let .draft(draft) = try ScriptAnswer.read(MadeScript.answer("return input + 'MARK';"), typesLatin: true) else { return }
        let ai = ScriptedAI(["Sure!", "Of course!", MadeScript.answer("return input + 'MARK!';")])
        let work = ScriptMaker.Work(idea: MadeScript.idea, change: "加感叹号", current: draft)
        _ = try ready(try await MadeScript.maker(ai).make(work))
        for asked in ai.asked {
            #expect(asked.map(\.role) == ["user", "assistant", "user"])
            #expect(asked[1].content[0].text.contains("MARK"))
            #expect(asked[2].content[0].text.contains("加感叹号"))
        }
        #expect(ai.asked[2][2].content[0].text.contains("couldn't be used"))
    }

    @Test func aScriptThatKeepsStoppingSaysWhy() async throws {
        let ai = ScriptedAI(Array(repeating: MadeScript.answer("throw new Error('bad date');"), count: 3))
        await #expect(throws: ScriptMaker.Failure.stops("bad date")) {
            try await MadeScript.maker(ai).make(.init(idea: MadeScript.idea))
        }
    }
}
