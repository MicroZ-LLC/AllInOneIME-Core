import AllInOneIMETestSupport
@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

@Suite struct ConversationWireTests {
    final class Field {
        let base = ComposerSessionTests.Client()
        var context = WireContext(sel: [0, 0], before: "")

        var host: TestHost { base.engine.host }
        var session: ComposerSession { host.sessions[1]! }
        var input: Input { session.composer.input }

        init(title: String = "Ann - Slack") {
            host.timers = base.engine.clock
            host.title = title
            base.send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
            session.composer.engine = FakeEngine()
            session.feed {
                $0.inputLanguages = [.english, .chinese]
                $0.setInputMode(.english)
                return []
            }
            base.engine.runUntilIdle()
        }

        func answer() {
            for _ in 0..<4 {
                host.conversationAsked.withLock { asked in defer { asked = nil }; return asked }?()
                base.engine.runUntilIdle()
                for push in base.engine.takePushes(for: base.connection) {
                    guard let frame = try? WireJSON.decode(EngineFrame.self, from: push), case .apply = frame.message else { continue }
                    base.send(.applied(re: frame.id, ok: true, reason: nil, ctx: context))
                }
            }
        }

        func comeBack(title: String, focus: UInt32, before: String = "") {
            host.title = title
            context = WireContext(sel: [before.utf16.count, before.utf16.count], before: before)
            base.send(.blur(sid: 1))
            base.send(.focus(sid: 1, focus: focus, field: nil))
            answer()
        }

        func switchTo(_ language: Language) {
            guard input != .language(language) else { return }
            for down in [true, false] {
                base.t += 50
                let key = WireKey(vk: 0x10, scan: 0x2A, text: "", modifiers: down ? [.shift, .leftShift] : [])
                let frame = KeyFrame(sid: 1, t: base.t, key: key, ctx: context)
                base.send(down ? .keyDown(frame) : .keyUp(frame))
            }
            #expect(input == .language(language))
        }
    }

    @Test func aPrivateFieldRemembersNoInput() {
        let field = Field()
        var hidden = field.session.field
        hidden.scopes = [WireField.privateScope]
        field.base.send(.focus(sid: 1, focus: 1, field: hidden))
        field.comeBack(title: "Ann - Slack", focus: 2)
        field.switchTo(.chinese)
        field.base.send(.blur(sid: 1))
        hidden.scopes = []
        field.base.send(.focus(sid: 1, focus: 3, field: hidden))
        field.switchTo(.english)
        field.comeBack(title: "Bob - Slack", focus: 4)
        field.comeBack(title: "Ann - Slack", focus: 5)
        #expect(field.input == .language(.english))
    }

    @Test func aFieldThatTurnedPrivateIsNotReadForItsChat() throws {
        for turnsPrivate in [false, true] {
            let field = Field()
            field.base.send(.blur(sid: 1))
            field.base.send(.focus(sid: 1, focus: 2, field: nil))
            let answer = try #require(field.host.conversationAsked.withLock { $0 })
            var now = field.session.field
            now.scopes = [turnsPrivate ? WireField.privateScope : 0]
            field.base.send(.focus(sid: 1, focus: 2, field: now))
            field.base.engine.runUntilIdle()
            _ = field.base.engine.takePushes(for: field.base.connection)
            answer()
            field.base.engine.runUntilIdle()
            #expect(field.base.engine.takePushes(for: field.base.connection).isEmpty == turnsPrivate)
        }
    }

    @Test func aSwitchInAPrivateFieldIsNotLearnedOnceItTurnsOrdinary() {
        for isPrivate in [false, true] {
            let field = Field()
            field.comeBack(title: "Ann - Slack", focus: 2)
            field.switchTo(.chinese)
            field.switchTo(.english)
            field.comeBack(title: "Bob - Slack", focus: 3)
            let ordinary = field.session.field
            var hidden = ordinary
            hidden.scopes = [isPrivate ? WireField.privateScope : 1]
            field.base.send(.blur(sid: 1))
            field.base.send(.focus(sid: 1, focus: 4, field: hidden))
            field.switchTo(.chinese)
            field.host.title = "Ann - Slack"
            field.base.send(.focus(sid: 1, focus: 4, field: ordinary))
            field.answer()
            field.comeBack(title: "Bob - Slack", focus: 5)
            field.switchTo(isPrivate ? .chinese : .english)
            field.comeBack(title: "Ann - Slack", focus: 6)
            #expect(field.input == .language(isPrivate ? .english : .chinese), "private: \(isPrivate)")
        }
    }

    @Test(arguments: [[true, false], [false, true], [false, true, false]])
    func aLateAnswerNeverCrossesIntoOrOutOfAPrivateField(_ turns: [Bool]) throws {
        let field = Field()
        let ordinary = field.session.field
        var hidden = ordinary
        hidden.scopes = [WireField.privateScope]
        field.base.send(.focus(sid: 1, focus: 2, field: turns[0] ? hidden : ordinary))
        field.answer()
        field.session.feed { _ in [.commit("x")] }
        field.base.engine.runUntilIdle()
        let push = try #require(field.base.engine.takePushes(for: field.base.connection).last)
        let id = try WireJSON.decode(EngineFrame.self, from: push).id
        for isPrivate in turns.dropFirst() {
            field.base.send(.focus(sid: 1, focus: 2, field: isPrivate ? hidden : ordinary))
        }
        field.base.send(.applied(re: id, ok: true, reason: nil, ctx: WireContext(sel: [6, 6], before: "secret")))
        #expect(field.session.context?.before != "secret")
    }

    @Test func aFieldThatChangesAfterTypingBelongsToTheChatItShowsNow() {
        let field = Field()
        field.comeBack(title: "Ann - Slack", focus: 2)
        field.switchTo(.english)
        field.base.send(.keyDown(KeyFrame(sid: 1, t: 9000, key: WireKey(vk: 0x41, scan: 0x1E, text: "a", textIgnoringModifiers: "a"), ctx: field.context)))
        field.host.title = "Bob - Slack"
        var changed = field.session.field
        changed.readOnly = true
        field.base.send(.focus(sid: 1, focus: 2, field: changed))
        field.switchTo(.chinese)
        field.answer()
        field.comeBack(title: "Ann - Slack", focus: 3)
        #expect(field.input == .language(.english))
        field.comeBack(title: "Bob - Slack", focus: 4)
        #expect(field.input == .language(.chinese))
    }

    @Test func aFieldToldAnewKeepsTheInputSwitchedTo() {
        let field = Field()
        field.comeBack(title: "Ann - Slack", focus: 2, before: "我们")
        #expect(field.input == .language(.chinese))
        field.switchTo(.english)
        var changed = field.session.field
        changed.readOnly = true
        field.base.send(.focus(sid: 1, focus: 2, field: changed))
        field.answer()
        #expect(field.input == .language(.english))
    }

    @Test func eachConversationComesBackInItsOwnInput() {
        let field = Field()
        field.comeBack(title: "Ann - Slack", focus: 2)
        field.switchTo(.chinese)
        field.comeBack(title: "Bob - Slack", focus: 3)
        field.switchTo(.english)
        field.comeBack(title: "(2) Ann - Slack", focus: 4)
        #expect(field.input == .language(.chinese))
        field.comeBack(title: "Bob - Slack", focus: 5)
        #expect(field.input == .language(.english))
    }

    @Test func aSwitchBeforeTheChatIsReadIsItsOwnToo() {
        let field = Field()
        field.host.title = "Ann - Slack"
        field.base.send(.blur(sid: 1))
        field.base.send(.focus(sid: 1, focus: 2, field: nil))
        field.switchTo(.chinese)
        field.answer()
        field.comeBack(title: "Bob - Slack", focus: 3)
        field.switchTo(.english)
        field.comeBack(title: "Ann - Slack", focus: 4)
        #expect(field.input == .language(.chinese))
    }

    @Test func theTextBeforeTheCaretSaysWhichLanguage() {
        let field = Field()
        field.comeBack(title: "Notes", focus: 2, before: "今天下午我们开会讨论")
        #expect(field.input == .language(.chinese))
        field.comeBack(title: "Notes", focus: 3)
        #expect(field.input == .language(.english), "back to how the app starts, with nothing to say otherwise")
    }

    @Test(arguments: [true, false])
    func aFieldThatTurnsPrivateBeforeItIsReadKeepsItsInput(_ turns: Bool) {
        let field = Field()
        field.host.title = "Notes"
        field.context = WireContext(sel: [10, 10], before: "今天下午我们开会讨论")
        field.base.send(.blur(sid: 1))
        field.base.send(.focus(sid: 1, focus: 2, field: nil))
        field.host.conversationAsked.withLock { asked in defer { asked = nil }; return asked }?()
        field.base.engine.runUntilIdle()
        var hidden = field.session.field
        hidden.scopes = [WireField.privateScope]
        if turns { field.base.send(.focus(sid: 1, focus: 2, field: hidden)) }
        field.answer()
        #expect(field.input == .language(turns ? .english : .chinese))
    }

    @Test func aFieldToldAnewIsReadAgain() {
        let field = Field()
        field.host.title = "Notes"
        field.context = WireContext(sel: [10, 10], before: "今天下午我们开会讨论")
        field.base.send(.blur(sid: 1))
        field.base.send(.focus(sid: 1, focus: 2, field: nil))
        var changed = field.session.field
        changed.scopes = [1]
        field.base.send(.focus(sid: 1, focus: 2, field: changed))
        field.answer()
        #expect(field.input == .language(.chinese))
    }

    @Test func whatIsTypedBeforeTheAnswerComesIsNotSwitched() {
        let field = Field()
        field.host.title = "Ann - Slack"
        field.context = WireContext(sel: [10, 10], before: "今天下午我们开会讨论")
        field.base.send(.blur(sid: 1))
        field.base.send(.focus(sid: 1, focus: 2, field: nil))
        field.base.type("a")
        field.answer()
        #expect(field.input == .language(.english))
    }
}

@Suite struct SelectionKeptWireTests {
    private func field(replaced: Bool, range: Range<Int> = 0..<5, before: WireField? = nil, after: WireField? = nil) -> ConversationWireTests.Field {
        let field = ConversationWireTests.Field(title: "")
        func turns(into wire: WireField?) {
            if let wire { _ = field.session.focus(serial: field.session.focusSerial, field: wire) }
        }
        turns(into: before)
        field.context = WireContext(sel: [0, 5], before: "", selText: "hello")
        let selection = Composer.Selection(text: "hello", range: range)
        let shift = WireKey(vk: 0x10, scan: 0x2A, text: "", modifiers: [])
        field.base.send(.keyUp(KeyFrame(sid: 1, t: field.base.t, key: shift, ctx: field.context)))
        field.session.feed { _ in [.replaceSelection("HELLO", selection)] }
        if replaced { field.context = WireContext(sel: [5, 5], before: "HELLO") }
        turns(into: after)
        for _ in 0..<4 {
            field.answer()
            field.base.engine.clock.advance(by: 0.5)
        }
        return field
    }

    @Test func anAppThatKeepsItsSelectionIsRemembered() {
        let field = field(replaced: false)
        #expect(field.host.learned.selectionOffApps == [field.session.field.app])
    }

    @Test func soIsOneThatTakesNoTextAfterItsSelection() {
        let field = field(replaced: false, range: 5..<5)
        #expect(field.host.learned.selectionOffApps == [field.session.field.app])
    }

    @Test(arguments: [true, false])
    func aPrivateFieldTeachesNothingOfTheSelection(_ isPrivateFirst: Bool) {
        var hidden = GoldenWriter.notepad
        hidden.scopes = [WireField.privateScope]
        let field = field(replaced: false, before: isPrivateFirst ? hidden : nil, after: isPrivateFirst ? nil : hidden)
        #expect(field.host.learned.selectionOffApps == [])
    }

    @Test func anAppThatTakesTheResultIsNot() {
        #expect(field(replaced: true).host.learned.selectionOffApps == [])
    }
}
