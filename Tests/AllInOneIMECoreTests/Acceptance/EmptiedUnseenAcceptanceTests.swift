import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct EmptiedUnseenAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Keys = TeamsAtAccessibilityCaretBeforeRunTests

    static let otherKeys: [(name: String, key: KeyEvent)] = [
        ("←", TeamsAtPasteWindowLaterEventAcceptanceTests.leftArrow), ("→", FakeHost.right), ("↑", FakeHost.up), ("↓", FakeHost.down),
        ("⌫", TeamsAt.Backspace.backspace), ("⇥", FakeHost.tab), ("⎋", FakeHost.escape),
        ("⌘⌫", Keys.commandBackspace), ("⌘X", Keys.commandX), ("⌃U", Keys.controlU), ("⌘V", TeamsAtAccessibilityCaretAsyncTests.commandV),
        ("⌘A", KeyEvent(keyCode: 0x00, characters: "a", charactersIgnoringModifiers: "a", modifiers: .command)),
        ("⌘Z", KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)),
    ]

    @Test(arguments: Box.reads, Box.Way.allCases)
    func inABoxThatThePageEmptiedTheMagicKeyOpensItsList(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try Box.written(field, trigger: trigger, input: input, before: way)
                let ask = try Box.asked(by: way, in: typist)
                Box.answer(0, ask, in: typist)
                typist.magicKey()
                #expect(Box.opened(typist, over: Box.text(in: input)),
                        "\(field), \(input): \(way.rawValue), the answer 0, \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads)
    func theAnswerAtTheFocusCountsWhenReturnGotNone(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let typist = try Box.written(field, trigger: trigger, before: .enter)
            _ = try Box.asked(by: .enter, in: typist)
            Box.answer(0, try Box.asked(by: .focus, in: typist), in: typist)
            typist.magicKey()
            #expect(Box.opened(typist, over: Box.sent), "\(field): ⏎, the app came back, the answer 0, \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func withoutTheAnswerZeroOnlyAReturnThatGotNoAnswerOpensTheList(field: Magic.Field, way: Box.Way) throws {
        let answers: [[Int?]] = [[], [nil], [Box.sent.count]]
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for told in answers {
                    let typist = try Box.written(field, trigger: trigger, input: input, before: way)
                    let ask = try Box.asked(by: way, in: typist)
                    for offset in told { Box.answer(offset, ask, in: typist) }
                    typist.magicKey()
                    Box.expect(opens: way.isReturn && told.isEmpty, typist, trigger, input, over: Box.text(in: input),
                               "\(field), \(input): \(way.rawValue), the answers \(told)")
                }
            }
        }
    }

    @Test(arguments: Box.reads)
    func arrowKeysBackspaceTabEscapeAndShortcutsAskNothing(field: Magic.Field) throws {
        for (name, key) in Self.otherKeys {
            let typist = try Box.written(field, before: .enter)
            let handled = typist.rig.press(key)
            try #require(!handled && typist.rig.idle, "the premise (\(name) is the app's): \(field): \(typist.state)")
            #expect(typist.host.caretOffsetReads.isEmpty,
                    "\(field): \(name) asked \(typist.host.caretOffsetReads.count) reads, none wanted: \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, [Box.Kind.webView, .both])
    func inAWebViewHostTheseKeysStillAsk(field: Magic.Field, kind: Box.Kind) throws {
        for (name, key) in Self.otherKeys {
            let typist = try Box.written(field, before: .enter, in: kind)
            let handled = typist.rig.press(key)
            try #require(!handled && typist.rig.idle, "the premise (\(name) is the app's): \(field), \(kind.rawValue): \(typist.state)")
            #expect(typist.host.caretOffsetReads.count == 1,
                    "\(field), \(kind.rawValue): \(name) asked \(typist.host.caretOffsetReads.count) reads, one wanted: \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, [Box.Kind.webView, .both])
    func aWebViewHostStillAsksOnceAfterReturnAClickAndAtTheFocus(field: Magic.Field, kind: Box.Kind) throws {
        for way in Box.Way.allCases {
            for trigger in Magic.allTriggers {
                let typist = try Box.written(field, trigger: trigger, before: way, in: kind)
                Box.answer(0, try Box.asked(by: way, in: typist), in: typist)
                typist.magicKey()
                #expect(Box.opened(typist, over: Box.sent),
                        "\(field), \(kind.rawValue): \(way.rawValue), the answer 0, \(trigger): \(typist.state)")
            }
        }
    }

    private func isAsItWas(_ typist: Box.Typist, _ trigger: String, _ input: Language, said: String) {
        #expect(typist.host.caretOffsetReads.isEmpty, "\(said): asked \(typist.host.caretOffsetReads.count) reads, none wanted")
        Box.answer(0, (1, typist.host.session.fieldSession), in: typist)
        typist.magicKey()
        #expect(Box.typedItself(typist, trigger, input, after: Box.text(in: input)), "\(said), \(trigger): \(typist.state)")
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func inAnAppOfNeitherKindNothingIsAskedAndNothingChanges(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let neither = try Box.written(field, trigger: trigger, input: input, before: way, in: .neither)
                try way.happens(in: neither)
                isAsItWas(neither, trigger, input, said: "\(field), \(input), neither kind: \(way.rawValue)")

                let other = try Box.written(field, trigger: trigger, input: input, before: way, in: .neither)
                other.host.session.services.emptiedUnseen = { $0 == "com.example.browser" }
                try way.happens(in: other)
                isAsItWas(other, trigger, input, said: "\(field), \(input), only another app is of this kind: \(way.rawValue)")
            }
        }
    }

    @Test(arguments: Box.reads, [Box.Kind.browser, .both])
    func inAPasswordFieldNothingIsAsked(field: Magic.Field, kind: Box.Kind) throws {
        let typist = try Box.typist(field, there: Box.sent, in: kind)
        typist.host.passwordField = true
        typist.host.focus()
        typist.host.send(.passwordField(true, focus: typist.host.session.fieldSession))
        let known = typist.host.caretOffsetReads.count
        for way in Box.Way.inTheField { try way.happens(in: typist) }
        for (_, key) in Self.otherKeys { typist.rig.press(key) }
        #expect(typist.host.caretOffsetReads.count == known,
                "\(field), \(kind.rawValue): a password field, asked \(typist.host.caretOffsetReads.count - known) reads: \(typist.state)")

        let told = try Box.typist(field, there: Box.sent, in: kind)
        told.host.passwordField = true
        told.host.send(.blur)
        told.host.send(.focus(FieldInfo(app: told.host.app, terminal: false, secure: true)))
        for way in Box.Way.inTheField { try way.happens(in: told) }
        #expect(told.host.caretOffsetReads.isEmpty,
                "\(field), \(kind.rawValue): the focus told a password field, asked \(told.host.caretOffsetReads.count) reads: \(told.state)")
    }

    @Test(arguments: Box.reads, [Box.Kind.browser, .both])
    func withSecureInputOnNothingIsAsked(field: Magic.Field, kind: Box.Kind) throws {
        let typist = try Box.typist(field, there: Box.sent, in: kind)
        typist.host.session.services.secureInputActive = { true }
        for way in Box.Way.allCases { try way.happens(in: typist) }
        for (_, key) in Self.otherKeys { typist.rig.press(key) }
        #expect(typist.host.caretOffsetReads.isEmpty,
                "\(field), \(kind.rawValue): secure input, asked \(typist.host.caretOffsetReads.count) reads: \(typist.state)")

        let byField = try Box.typist(field, there: Box.sent, in: kind)
        byField.host.secure = true
        for way in Box.Way.keys { try way.happens(in: byField) }
        #expect(byField.host.caretOffsetReads.isEmpty,
                "\(field), \(kind.rawValue): the keys tell secure input, asked \(byField.host.caretOffsetReads.count) reads: \(byField.state)")
    }

    @Test(arguments: [Magic.Field.terminal, .terminalMacReads])
    func inATerminalNothingIsAsked(field: Magic.Field) throws {
        let typist = try Box.typist(field)
        typist.type("ls")
        for way in Box.Way.allCases { try way.happens(in: typist) }
        #expect(typist.host.caretOffsetReads.isEmpty,
                "\(field): a terminal asked \(typist.host.caretOffsetReads.count) reads: \(typist.state)")
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func withAKeyCombinationAsMagicKeyNothingChanges(field: Magic.Field, way: Box.Way) async throws {
        let answers: [[Int?]] = [[], [nil], [0]]
        try await withInterfaceLanguage("en") {
            for input in Magic.inputs {
                for told in answers {
                    for (kind, asksForIt) in [(Box.Kind.neither, false), (.browser, true)] {
                        func after() throws -> Box.Typist {
                            let typist = try Box.written(field, trigger: "~", input: input, before: way, in: kind, chord: MagicChordAcceptanceTests.chord)
                            try way.happens(in: typist)
                            if asksForIt, let ask = typist.host.caretOffsetReads.last { for offset in told { Box.answer(offset, ask, in: typist) } }
                            return typist
                        }
                        let said = "\(field), \(input), \(kind.rawValue): \(way.rawValue), the answers \(told)"
                        let character = try after()
                        character.magicKey()
                        #expect(Box.typedItself(character, "~", input, after: Box.text(in: input)), "\(said), ~: \(character.state)")
                        let chord = try after()
                        let handled = chord.rig.press(MagicChordAcceptanceTests.chordKey)
                        #expect(handled && Box.opened(chord, over: Box.text(in: input)), "\(said), ⌥␣: \(chord.state)")
                    }
                }
            }
        }
    }
}
