@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

@Suite struct TypeOutWireTests {
    final class Field {
        let base = ComposerSessionTests.Client()
        var text: String
        var answers = true, takesFixes = true, selected = 0, behind = 0
        var refuses: (Field) -> Bool = { _ in false }
        var readsRefused = 0, newline = "\n", isOldBox = false, takesArrows = true, capsLock = false
        var anArrowTakes = 0.0
        let clicked = Locked(initialState: false)
        private(set) var commits = 0
        private var (stepsBack, nextArrow) = (0, 0.0)
        private var answered: UInt32 = 0

        var host: TestHost { base.engine.host }
        var session: ComposerSession { host.sessions[1]! }

        init(_ text: String = "", edit: (inout Config) -> Void = { _ in }) {
            self.text = text
            host.timers = base.engine.clock
            host.heldKeys = HeldKeyProbe(clicked: { [clicked] in clicked.withLock { value in defer { value = false }; return value } })
            edit(&host.typingConfig)
            base.send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
        }

        var context: WireContext {
            let caret = text.utf16.count - behind
            var told = WireContext(
                sel: [caret, caret + selected], before: String(text.dropLast(behind).suffix(32)), after: String(text.suffix(behind)))
            told.keepsNoDraft = isOldBox
            return told
        }

        private var typedOnly: WireContext { WireContext(sel: [0, 0], before: String(text.dropLast(behind).suffix(3))) }

        func apply(_ outputs: [Output]) {
            for case let .commit(new, before, after, _) in outputs {
                commits += 1
                let rest = text.suffix(behind).dropFirst(after), new = new.replacingOccurrences(of: "\n", with: newline)
                text = takesFixes || before == 0 ? text.dropLast(behind).dropLast(before) + new + rest : text
                behind = rest.count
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
                walk()
                for push in base.engine.takePushes(for: base.connection) {
                    guard let frame = try? WireJSON.decode(EngineFrame.self, from: push), case let .apply(_, _, outputs) = frame.message
                    else { continue }
                    if outputs.isEmpty { readsRefused -= 1 }
                    let refused = outputs.isEmpty ? readsRefused >= 0 : refuses(self)
                    if !refused { apply(outputs) }
                    answer(frame.id, ok: !refused, !answers || refused ? nil : isOldBox && !outputs.isEmpty ? typedOnly : context)
                }
            }
        }

        private func walk() {
            stepsBack += host.caretMoves.withLock { moves in defer { moves = [] }; return moves.reduce(0, +) }
            guard takesArrows else { return stepsBack = 0 }
            while stepsBack != 0, base.engine.clock.now >= nextArrow {
                let key = WireKey(
                    vk: stepsBack > 0 ? 0x25 : 0x27, scan: 1, extended: true, text: "", textIgnoringModifiers: "",
                    modifiers: capsLock ? .capsLock : [])
                base.send(.keyDown(KeyFrame(sid: 1, t: 2000, key: key, ctx: context)))
                behind += stepsBack.signum()
                stepsBack -= stepsBack.signum()
                nextArrow = base.engine.clock.now + anArrowTakes
            }
        }

        func answer(_ push: UInt32, ok: Bool, _ context: WireContext? = nil, reason: String = "denied") {
            answered += 1
            let applied = ClientMessage.applied(re: push, ok: ok, reason: ok ? nil : reason, ctx: context)
            guard let data = try? WireJSON.encode(ClientFrame(id: 100_000 + answered, applied)) else { return }
            _ = base.engine.server.receive(data, on: base.connection)
            base.engine.runUntilIdle()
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
        #expect(field.host.learned.typosOff(in: field.session.field.app) == true && field.text != words)
    }

    @Test(arguments: [300, 2.0])
    func aPrivateFieldTeachesNothingAboutTypos(_ seconds: Double) {
        let field = Field { ($0.typeOutRate, $0.typeOutMistakes) = (40, true) }
        field.takesFixes = false
        var hidden = field.session.field
        hidden.scopes = [WireField.privateScope]
        field.base.send(.focus(sid: 1, focus: 1, field: hidden))
        field.typeOut(String(repeating: "the quick brown fox jumps over the lazy dog and runs away again. ", count: 12))
        field.run(seconds)
        _ = field.session.typingStops(insertingRest: false)
        #expect(field.commits > 20 && !field.host.learned.typosOff(in: hidden.app))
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

    private func held(_ field: Field, at typed: String, of words: String = "Hello there") throws -> UInt32 {
        _ = field.session.askField()
        field.run(0.1) { _ in false }
        field.typeOut(words)
        field.run { $0.text == typed }
        for _ in 0..<50 {
            field.base.engine.clock.advance(by: 0.01)
            field.base.engine.runUntilIdle()
            if let push = field.base.engine.takePushes(for: field.base.connection).first {
                return try WireJSON.decode(EngineFrame.self, from: push).id
            }
        }
        return try #require(nil)
    }

    private func answer(_ push: UInt32, _ field: Field, ok: Bool) {
        field.answer(push, ok: ok)
        field.run(5) { _ in false }
    }

    @Test(arguments: ["", "Hel"])
    func aCharacterRefusedOnceAKeyPutInTheRestIsPutBack(_ typed: String) throws {
        let field = Field("so: "), push = try held(field, at: "so: " + typed)
        field.apply(field.base.type("x"))
        #expect(field.text == "so: " + typed + "Hello there".dropFirst(typed.count + 1))
        field.text += "x"
        answer(push, field, ok: false)
        #expect(field.text == "so: Hello therex" && field.session.typingUnsure == nil)
    }

    @Test(arguments: ["", "Hel"])
    func aCharacterRefusedOnceTheFieldWasLeftIsPutBackThere(_ typed: String) throws {
        let field = Field("so: "), push = try held(field, at: "so: " + typed)
        field.apply(outputs(field.base.send(.blur(sid: 1))))
        answer(push, field, ok: false)
        #expect(field.text == "so: " + typed + "Hello there".dropFirst(typed.count + 1))
        _ = field.base.send(.focus(sid: 1, focus: 2, field: nil))
        field.run(5) { _ in false }
        #expect(field.text == "so: Hello there" && field.session.typingUnsure == nil)
    }

    @Test(arguments: [false, true])
    func aCharacterRefusedIsNotPutIntoAFieldThatTurnedPrivate(_ answersLate: Bool) throws {
        let field = Field("so: "), push = try held(field, at: "so: Hel")
        field.apply(outputs(field.base.send(.blur(sid: 1))))
        if !answersLate { answer(push, field, ok: false) }
        var hidden = field.session.field
        hidden.scopes = [WireField.privateScope]
        _ = field.base.send(.focus(sid: 1, focus: 2, field: hidden))
        if answersLate { answer(push, field, ok: false) }
        field.run(5) { _ in false }
        #expect(field.session.field.keepsNothing && field.text == "so: Helo there")
        #expect(field.session.typingUnsure == nil)
    }

    @Test func aCharacterRefusedIsNotPutOverASelection() throws {
        let field = Field("so: "), push = try held(field, at: "so: Hel")
        field.apply(field.base.type("x"))
        field.text += "x"
        field.selected = 3
        answer(push, field, ok: false)
        #expect(field.text == "so: Helo therex")
    }

    @Test func aCharacterTakenBeforeTheAnswerComesIsNotPutInTwice() throws {
        let field = Field(), push = try held(field, at: "Hel")
        field.apply([.commit(text: "l")])
        field.apply(field.base.type("x"))
        answer(push, field, ok: true)
        #expect(field.text == "Hello there" && field.session.typingUnsure == nil)
    }

    @Test(arguments: ["", "so: "], [false, true])
    func aResultOfOneCharacterRefusedIsPutInAfterAll(_ before: String, _ leaves: Bool) throws {
        let field = Field(before), push = try held(field, at: before, of: "é")
        field.apply(leaves ? outputs(field.base.send(.blur(sid: 1))) : field.base.type("x"))
        #expect(field.text == before)
        if !leaves { field.text += "x" }
        field.answer(push, ok: false)
        if leaves { _ = field.base.send(.focus(sid: 1, focus: 2, field: nil)) }
        field.run(5) { _ in false }
        #expect(field.text == before + "é" + (leaves ? "" : "x"))
    }

    @Test(arguments: [false, true])
    func aFirstCharacterRefusedIsNotPutInFrontOfOtherText(_ leaves: Bool) throws {
        let field = Field(), push = try held(field, at: "", of: "é")
        field.apply(leaves ? outputs(field.base.send(.blur(sid: 1))) : field.base.type("x"))
        field.text = "Something else"
        field.answer(push, ok: false)
        if leaves { _ = field.base.send(.focus(sid: 1, focus: 2, field: nil)) }
        field.run(5) { _ in false }
        #expect(field.text == "Something else")
    }

    @Test(arguments: [1, 3], [false, true])
    func whatPutsItBackIsTriedAgainWhenRefusedToo(_ times: Int, _ leaves: Bool) throws {
        let field = Field("so: "), push = try held(field, at: "so: Hel")
        field.apply(leaves ? outputs(field.base.send(.blur(sid: 1))) : field.base.type("x"))
        if !leaves { field.text += "x" }
        var refusals = times
        field.refuses = { _ in
            refusals -= 1
            return refusals >= 0
        }
        field.answer(push, ok: false)
        if leaves { _ = field.base.send(.focus(sid: 1, focus: 2, field: nil)) }
        field.run(5) { _ in false }
        #expect(field.text == "so: Hello there" + (leaves ? "" : "x") && field.session.typingUnsure == nil && refusals < 0)
    }

    @Test func textChangedWhereTheFieldDoesNotTellIsLeftAlone() throws {
        let words = "Hello there, this is a result longer than what the field tells of itself"
        let field = Field(), push = try held(field, at: "Hel", of: words)
        field.apply(field.base.type("x"))
        field.text = "HEl" + field.text.dropFirst(3)
        let changed = field.text
        answer(push, field, ok: false)
        #expect(field.text == changed)
    }

    @Test func textThatChangedMeanwhileIsLeftAlone() throws {
        let field = Field(), push = try held(field, at: "Hel")
        field.apply(field.base.type("x"))
        field.text = "Something else"
        answer(push, field, ok: false)
        #expect(field.text == "Something else")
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

    @Test(arguments: [false, true])
    func aFieldThatTurnsPrivateGetsNothingOfTheRest(_ leaves: Bool) {
        let field = Field()
        field.typeOut("Hello there")
        field.run { $0.text == "Hel" }
        var hidden = field.session.field
        hidden.scopes = [WireField.privateScope]
        field.apply(outputs(field.base.send(.focus(sid: 1, focus: 1, field: hidden))))
        field.apply(leaves ? outputs(field.base.send(.blur(sid: 1))) : field.base.type("x"))
        field.run(5) { _ in false }
        #expect(field.text == "Hel" && field.session.typingOut == nil)
    }

    private func outputs(_ answers: [EngineMessage]) -> [Output] {
        answers.flatMap { if case let .result(_, _, outputs) = $0 { outputs } else { [Output]() } }
    }
}
