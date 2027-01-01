@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

@Suite struct TypeOutWireTests {
    final class Field {
        let base = ComposerSessionTests.Client()
        var text: String
        var answers = true, takesFixes = true
        var refuses: (Field) -> Bool = { _ in false }
        private(set) var commits = 0

        var host: TestHost { base.engine.host }
        var session: ComposerSession { host.sessions[1]! }

        init(_ text: String = "", edit: (inout Config) -> Void = { _ in }) {
            self.text = text
            host.timers = base.engine.clock
            edit(&host.typingConfig)
            host.learnedHabits = LearnedStore(
                file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
            base.send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
        }

        var context: WireContext {
            WireContext(sel: [text.utf16.count, text.utf16.count], before: String(text.suffix(32)))
        }

        func apply(_ outputs: [Output]) {
            for case let .commit(new, before, _, _) in outputs {
                commits += 1
                text = takesFixes || before == 0 ? String(text.dropLast(before)) + new : text
            }
        }

        func typeOut(_ words: String, caretBack: Int? = nil) {
            session.feed { _ in [.typeOut(words)] + (caretBack.map { [.moveCaret(back: $0)] } ?? []) }
            base.engine.runUntilIdle()
        }

        func run(_ seconds: Double = 60, until done: (Field) -> Bool = { $0.session.typingOut == nil }) {
            let end = base.engine.clock.now + seconds
            while !done(self), base.engine.clock.now < end {
                base.engine.clock.advance(by: 0.01)
                base.engine.runUntilIdle()
                for push in base.engine.takePushes(for: base.connection) {
                    guard let frame = try? WireJSON.decode(EngineFrame.self, from: push), case let .apply(_, _, outputs) = frame.message
                    else { continue }
                    let refused = !outputs.isEmpty && refuses(self)
                    if !refused { apply(outputs) }
                    base.send(.applied(
                        re: frame.id, ok: !refused, reason: refused ? "denied" : nil, ctx: answers && !refused ? context : nil))
                }
            }
        }
    }

    @Test func aResultIsTypedOneCharacterAtATime() {
        let field = Field("so: ")
        field.typeOut("Hello, 你好")
        #expect(field.text == "so: ", "nothing at once")
        field.run()
        #expect(field.text == "so: Hello, 你好" && field.commits == 9)
    }

    @Test func itTakesAsLongAsTheSpeedSays() {
        let field = Field { $0.typeOutRate = 10 }
        field.typeOut(String(repeating: "a", count: 50))
        let began = field.base.engine.clock.now
        field.run()
        #expect((3...8).contains(field.base.engine.clock.now - began))
    }

    @Test func aTypoIsFixedAndTheTextEndsUpExactlyTheResult() {
        let words = String(repeating: "the quick brown fox jumps over the lazy dog and runs away again. ", count: 12)
        let field = Field { ($0.typeOutRate, $0.typeOutMistakes) = (40, true) }
        field.typeOut(words)
        field.run(300)
        #expect(field.text == words && field.commits > words.count, "\(field.commits) commits")
    }

    @Test func aFieldThatDoesNotTakeAFixHasNoMoreTypos() {
        let words = String(repeating: "the quick brown fox jumps over the lazy dog and runs away again. ", count: 12)
        let field = Field { ($0.typeOutRate, $0.typeOutMistakes) = (40, true) }
        field.takesFixes = false
        field.typeOut(words)
        field.run(300)
        #expect(field.host.learnedHabits?.typosOff(in: field.session.field.app) == true && field.text != words)
    }

    @Test func escStopsItAndAnyOtherKeyPutsInTheRest() {
        let stopped = Field()
        stopped.typeOut("Hello there")
        stopped.run { $0.text == "Hel" }
        let id = stopped.base.nextID
        let answer = stopped.base.send(.keyDown(KeyFrame(
            sid: 1, t: 2000, key: WireKey(vk: 0x1B, scan: 1, text: "", textIgnoringModifiers: "", modifiers: []), ctx: stopped.context)))
        #expect(answer.contains { if case .result(re: id, handled: true, outputs: _) = $0 { true } else { false } }, "\(answer)")
        stopped.run(5) { _ in false }
        #expect(stopped.text == "Hel")

        let hurried = Field()
        hurried.typeOut("Hello there")
        hurried.run { $0.text == "Hel" }
        hurried.apply(hurried.base.type("x"))
        #expect(hurried.text == "Hello there" && hurried.session.typingOut == nil)
    }

    @Test func aClickStopsItWhereItIs() {
        let field = Field()
        field.typeOut("Hello there")
        field.run { $0.text == "Hel" }
        field.host.clicked.withLock { $0 = true }
        field.run(5) { _ in false }
        #expect(field.text == "Hel" && field.session.typingOut == nil)
    }

    @Test func aFieldThatTellsNothingStillHasItAll() {
        let field = Field { $0.typeOutMistakes = true }
        field.answers = false
        field.typeOut("Hello there, how are you today?")
        field.run()
        #expect(field.text == "Hello there, how are you today?")
    }

    @Test(arguments: ["", "Hel"])
    func aCharacterRefusedIsTypedAgain(_ typed: String) {
        let field = Field()
        var refusals = 0
        field.refuses = {
            guard $0.text == typed, refusals < 3 else { return false }
            refusals += 1
            return true
        }
        field.typeOut("Hello there")
        field.run()
        #expect(field.text == "Hello there" && refusals == 3)
    }

    @Test func aFieldThatRefusesAllKeepsTheRestForTheNextKey() {
        let field = Field()
        field.refuses = { $0.text == "Hel" }
        field.typeOut("Hello there")
        field.run(5)
        #expect(field.text == "Hel" && field.session.typingOut != nil)
        field.apply(field.base.type("x"))
        #expect(field.text == "Hello there" && field.session.typingOut == nil)
    }

    @Test func anotherPushAnsweredFirstTypesNothingMore() {
        let field = Field()
        field.typeOut("Hello there")
        field.run { $0.text == "Hel" }
        var commits: [UInt32] = []
        func pushes() -> [EngineFrame] {
            field.base.engine.takePushes(for: field.base.connection).compactMap { try? WireJSON.decode(EngineFrame.self, from: $0) }
        }
        func pass() {
            for _ in 0..<50 {
                field.base.engine.clock.advance(by: 0.01)
                field.base.engine.runUntilIdle()
                commits += pushes().map(\.id)
            }
        }
        pass()
        let read = field.session.askField()
        _ = pushes()
        #expect(commits.count == 1 && read != nil)
        read.map { _ = field.base.send(.applied(re: $0, ok: true, reason: nil, ctx: field.context)) }
        pass()
        #expect(commits.count == 1)
        _ = field.base.send(.applied(re: commits[0], ok: true, reason: nil, ctx: field.context))
        pass()
        #expect(commits.count == 2)
    }

    @Test func aSnippetsCaretMovesOnceAllIsTyped() {
        let field = Field()
        field.typeOut("Hi ,", caretBack: 1)
        #expect(!field.host.performed.contains { $0.contains("moveCaret") })
        field.run()
        #expect(field.host.performed.contains { $0.contains("moveCaret") })
    }

    @Test(arguments: [false, true])
    func thePasswordFieldThatComesGetsNothingOfTheRest(_ leaves: Bool) {
        let field = Field()
        field.typeOut("Hello there")
        field.run { $0.text == "Hel" }
        field.apply(outputs(field.base.send(.focus(sid: 1, focus: 1, field: WireField(app: "win:notepad.exe", secure: true)))))
        field.apply(leaves ? outputs(field.base.send(.blur(sid: 1))) : field.base.type("x"))
        field.run(5) { _ in false }
        #expect(field.text == "Hel" && field.session.typingOut == nil)
    }

    private func outputs(_ answers: [EngineMessage]) -> [Output] {
        answers.flatMap { if case let .result(_, _, outputs) = $0 { outputs } else { [Output]() } }
    }
}
