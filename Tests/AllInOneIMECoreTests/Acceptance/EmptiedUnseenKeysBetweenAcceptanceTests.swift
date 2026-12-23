import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct EmptiedUnseenKeysBetweenAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Keys = TeamsAtAccessibilityCaretBeforeRunTests
    typealias Pastes = TeamsAtPasteGuardAcceptanceTests
    typealias Chord = MagicChordAcceptanceTests
    typealias Named = (name: String, key: KeyEvent)

    static let backspace: Named = ("⌫", TeamsAt.Backspace.backspace)
    static let commandA: Named = ("⌘A", KeyEvent(keyCode: 0x00, characters: "a", charactersIgnoringModifiers: "a", modifiers: .command))
    static let between: [Named] = [
        backspace, ("⌘⌫", Keys.commandBackspace), ("⌦", KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}")), commandA,
        ("←", TeamsAtPasteWindowLaterEventAcceptanceTests.leftArrow), ("→", FakeHost.right), ("↑", FakeHost.up), ("↓", FakeHost.down),
        ("⎋", FakeHost.escape),
    ]
    static let othersThatAreNotText: [Named] = [
        ("⇥", FakeHost.tab), ("⌘X", Keys.commandX), ("⌃U", Keys.controlU),
        ("⌘Z", KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)),
        ("⌥⌫", KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .option)),
        ("⇧←", KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .shift)),
        ("↖", KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}")), ("↘", KeyEvent(keyCode: VirtualKey.end, characters: "\u{F72B}")),
    ]
    static let notZero: [[Int?]] = [[], [nil], [Box.sent.count], [1]]
    static let signature = CustomCommand(name: "sig", type: .snippet, text: "Wei")
    static let pasteWindowPassed: TimeInterval = 0.6

    enum TextIn: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case letter = "a"
        case digit = "7"
        case mark = ","
        case space = "␣"
        case digitInChinese = "7 in Chinese input"
        case markInChinese = "， in Chinese input"
        case candidate = "你好 with ␣"
        case candidateByNumber = "你好 with 1"
        case snippet = "a snippet"

        var testDescription: String { rawValue }

        var input: Language {
            switch self {
            case .digitInChinese, .markInChinese, .candidate, .candidateByNumber: .chinese
            default: .english
            }
        }

        func goesIn(_ typist: Box.Typist, sourceLocation: SourceLocation = #_sourceLocation) throws {
            let (text, asks) = (typist.host.document, typist.host.caretOffsetReads.count)
            switch self {
            case .letter: typist.type("a")
            case .digit, .digitInChinese: typist.type("7")
            case .mark, .markInChinese: typist.type(",")
            case .space: typist.type(" ")
            case .candidate: typist.rig.pinyin("nihao")
            case .candidateByNumber: typist.rig.pinyin("nihao", pick: k("1"))
            case .snippet:
                typist.rig.world.config.customCommands = [EmptiedUnseenKeysBetweenAcceptanceTests.signature]
                typist.host.send(.configChanged)
                typist.magicKey()
                typist.type("sig")
                typist.rig.press(FakeHost.enter)
            }
            let (now, asksNow) = (typist.host.document, typist.host.caretOffsetReads.count)
            try #require(now.hasPrefix(text) && now.count > text.count && typist.rig.idle && asksNow == asks,
                         "the premise (\(rawValue) goes in and asks nothing): \(asksNow - asks) asked, \(typist.state)",
                         sourceLocation: sourceLocation)
        }
    }

    private func emptied(_ field: Magic.Field, trigger: String = "@", input: Language = .english, by way: Box.Way,
                         in kind: Box.Kind = .browser) throws -> Box.Typist {
        let typist = try Box.written(field, trigger: trigger, input: input, before: way, in: kind)
        Box.answer(0, try Box.asked(by: way, in: typist), in: typist)
        return typist
    }

    @discardableResult
    private func asksOnceMore(_ named: Named, in typist: Box.Typist, _ said: String,
                              sourceLocation: SourceLocation = #_sourceLocation) throws -> Box.Ask {
        let before = typist.host.caretOffsetReads
        let handled = typist.rig.press(named.key)
        try #require(!handled && typist.rig.idle, "the premise (\(named.name) is the app's): \(said): \(typist.state)",
                     sourceLocation: sourceLocation)
        let asks = typist.host.caretOffsetReads.dropFirst(before.count)
        #expect(asks.count == 1, "\(said), \(named.name) asked \(asks.count) reads, one more wanted: \(typist.state)",
                sourceLocation: sourceLocation)
        let ask = try #require(asks.last, "\(said), \(named.name) asked nothing: \(typist.state)", sourceLocation: sourceLocation)
        #expect(ask.id != before.last?.id && ask.focus == typist.host.session.fieldSession, "\(said), \(named.name): \(ask)",
                sourceLocation: sourceLocation)
        return ask
    }

    private func asksNothing(_ keys: [Named], in typist: Box.Typist, _ said: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for (name, key) in keys {
            let before = typist.host.caretOffsetReads.count
            typist.rig.press(key)
            #expect(typist.host.caretOffsetReads.count == before, "\(said), \(name) asked, nothing wanted: \(typist.state)",
                    sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func inABoxThatIsStillEmptyTheMagicKeyOpensItsListWhateverKeysCameBetween(field: Magic.Field, way: Box.Way) throws {
        let rows: [[Named]] = Self.between.map { [$0] } + [[Self.commandA, Self.backspace], [Self.backspace, Self.backspace, Self.backspace]]
        for trigger in Magic.allTriggers {
            for keys in rows {
                let typist = try Box.written(field, trigger: trigger, before: way)
                var answered = 0
                func theBoxIsEmpty() {
                    let asks = typist.host.caretOffsetReads
                    for ask in asks.dropFirst(answered) { Box.answer(0, ask, in: typist) }
                    answered = asks.count
                }
                try way.happens(in: typist)
                theBoxIsEmpty()
                for (_, key) in keys {
                    typist.rig.press(key)
                    theBoxIsEmpty()
                }
                typist.magicKey()
                #expect(Box.opened(typist, over: Box.sent),
                        "\(field): \(way.rawValue), the page empties its box, \(keys.map(\.name).joined(separator: " ")), \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func aKeyInBetweenAsksOnceMoreAndTheAnswerZeroOpensTheList(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for key in Self.between {
                    let typist = try emptied(field, trigger: trigger, input: input, by: way)
                    let said = "\(field), \(input): \(way.rawValue)"
                    Box.answer(0, try asksOnceMore(key, in: typist, said), in: typist)
                    typist.magicKey()
                    #expect(Box.opened(typist, over: Box.text(in: input)), "\(said), \(key.name), the answer 0, \(trigger): \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func ofTwoKeysInBetweenEachAsksOnceMore(field: Magic.Field, way: Box.Way) throws {
        for first in Self.between {
            for second in Self.between {
                for answered in [true, false] {
                    let typist = try Box.written(field, before: way)
                    let said = "\(field): \(way.rawValue), \(first.name) \(second.name), each question answered \(answered)"
                    var ask = try Box.asked(by: way, in: typist)
                    for key in [first, second] {
                        if answered { Box.answer(0, ask, in: typist) }
                        ask = try asksOnceMore(key, in: typist, said)
                    }
                    Box.answer(0, ask, in: typist)
                    typist.magicKey()
                    #expect(Box.opened(typist, over: Box.sent), "\(said), the answer 0 to the last, @: \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func aLongRowOfKeysAsksEachTime(field: Magic.Field, way: Box.Way) throws {
        let rows: [(String, [Named])] = [
            ("⌫ held", Array(repeating: Self.backspace, count: 30)), ("every key in turn", Self.between + Self.between.reversed()),
            ("keys that are not text", Self.othersThatAreNotText),
        ]
        for (what, keys) in rows {
            for zero in [true, false] {
                let typist = try emptied(field, by: way)
                let said = "\(field): \(way.rawValue), \(what)"
                let asks = try keys.map { try asksOnceMore($0, in: typist, said) }
                if zero, let last = asks.last { Box.answer(0, last, in: typist) }
                typist.magicKey()
                #expect(zero ? Box.opened(typist, over: Box.sent) : Box.typedItself(typist, "@", after: Box.sent),
                        "\(said), the answer 0 to the last \(zero), @: \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func withoutAZeroForTheNewestQuestionTheMagicKeyTypesItsOwnCharacter(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for key in Self.between {
                    for told in Self.notZero {
                        let typist = try emptied(field, trigger: trigger, input: input, by: way)
                        let said = "\(field), \(input): \(way.rawValue), the answer 0"
                        let ask = try asksOnceMore(key, in: typist, said)
                        for offset in told { Box.answer(offset, ask, in: typist) }
                        typist.magicKey()
                        #expect(Box.typedItself(typist, trigger, input, after: Box.text(in: input)),
                                "\(said), \(key.name), the answers \(told), \(trigger): \(typist.state)")
                    }
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func anAnswerToAnOlderQuestionIsNotUsed(field: Magic.Field, way: Box.Way) throws {
        for trigger in Magic.allTriggers {
            for key in Self.between {
                let late = try Box.written(field, trigger: trigger, before: way)
                let said = "\(field): \(way.rawValue)"
                let older = try Box.asked(by: way, in: late)
                try asksOnceMore(key, in: late, said)
                Box.answer(0, older, in: late)
                late.magicKey()
                #expect(Box.typedItself(late, trigger, after: Box.sent),
                        "\(said), \(key.name), then the answer 0 to the question before it, \(trigger): \(late.state)")

                for offset in [nil, Box.sent.count] {
                    let newest = try Box.written(field, trigger: trigger, before: way)
                    let older = try Box.asked(by: way, in: newest)
                    Box.answer(0, try asksOnceMore(key, in: newest, said), in: newest)
                    Box.answer(offset, older, in: newest)
                    newest.magicKey()
                    #expect(Box.opened(newest, over: Box.sent), """
                        \(said), \(key.name), the answer 0, then \(String(describing: offset)) to the question before it, \(trigger): \(newest.state)
                        """)
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func afterTextTheKeysAskNothing(field: Magic.Field, way: Box.Way) throws {
        for text in TextIn.allCases {
            for key in Self.between + Self.othersThatAreNotText {
                let typist = try emptied(field, input: text.input, by: way)
                try text.goesIn(typist)
                asksNothing([key, key], in: typist, "\(field): \(way.rawValue), the answer 0, \(text.rawValue)")
            }
            let later = try emptied(field, input: text.input, by: way)
            let said = "\(field): \(way.rawValue), the answer 0"
            Box.answer(0, try asksOnceMore(Self.backspace, in: later, said), in: later)
            try text.goesIn(later)
            asksNothing(Self.between, in: later, "\(said), ⌫, the answer 0, \(text.rawValue)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func aNewQuestionAfterTextLetsTheKeysAskAgain(field: Magic.Field, way: Box.Way) throws {
        for again in Box.Way.allCases {
            for key in Self.between {
                let typist = try emptied(field, by: way)
                try TextIn.letter.goesIn(typist)
                let said = "\(field): \(way.rawValue), the answer 0, a, \(again.rawValue)"
                Box.answer(0, try Box.asked(by: again, in: typist), in: typist)
                Box.answer(0, try asksOnceMore(key, in: typist, said), in: typist)
                typist.magicKey()
                #expect(Box.opened(typist, over: Box.sent + "a"), "\(said), \(key.name), the answer 0, @: \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func pinyinGivenUpInThePanelIsNoTextThatWentIn(field: Magic.Field, way: Box.Way) throws {
        for key in Self.between {
            let typist = try emptied(field, input: .chinese, by: way)
            typist.type("ni")
            let handled = typist.rig.press(FakeHost.escape)
            try #require(handled && typist.rig.idle && typist.host.document == Box.picked && typist.host.caretOffsetReads.count == 1,
                         "the premise (ni is given up in the panel): \(field), \(way.rawValue): \(typist.state)")
            let said = "\(field): \(way.rawValue), the answer 0, ni ⎋"
            Box.answer(0, try asksOnceMore(key, in: typist, said), in: typist)
            typist.magicKey()
            #expect(Box.opened(typist, over: Box.picked), "\(said), \(key.name), the answer 0, @: \(typist.state)")
        }
    }

    private func pasted(_ paste: KeyEvent, _ name: String, into typist: Box.Typist, _ said: String) throws -> (ask: Box.Ask, at: TimeInterval) {
        typist.host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        typist.host.clipboard = .text("bob")
        let at = ProcessInfo.processInfo.systemUptime
        return (try asksOnceMore((name, paste), in: typist, said), at)
    }

    private func stillInTheWindow(since at: TimeInterval) throws {
        try #require(ProcessInfo.processInfo.systemUptime - at < LastTyped.pasteWindow, "the premise: the machine was held up")
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func whileAPasteMayStillArriveTheAnswerZeroDoesNotCount(field: Magic.Field, way: Box.Way) throws {
        for (name, paste) in Pastes.pastes {
            for trigger in Magic.allTriggers {
                let typist = try emptied(field, trigger: trigger, by: way)
                let said = "\(field): \(way.rawValue), the answer 0"
                let (ask, at) = try pasted(paste, name, into: typist, said)
                Box.answer(0, ask, in: typist)
                typist.magicKey()
                try stillInTheWindow(since: at)
                #expect(Box.typedItself(typist, trigger, after: Box.sent), "\(said), \(name), the answer 0, \(trigger): \(typist.state)")
            }
            for key in Self.between {
                let typist = try emptied(field, by: way)
                let said = "\(field): \(way.rawValue), the answer 0, \(name)"
                let (_, at) = try pasted(paste, name, into: typist, said)
                Box.answer(0, try asksOnceMore(key, in: typist, said), in: typist)
                typist.magicKey()
                try stillInTheWindow(since: at)
                #expect(Box.typedItself(typist, "@", after: Box.sent), "\(said), \(key.name) at once, the answer 0, @: \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func halfASecondAfterAPasteTheNextKeysAnswerCounts(field: Magic.Field, way: Box.Way) throws {
        let said = "\(field): \(way.rawValue), the answer 0, ⌘V, \(Self.pasteWindowPassed) s"
        let typists = try Self.between.map { _ in
            let typist = try emptied(field, by: way)
            _ = try pasted(Pastes.commandV, "⌘V", into: typist, said)
            return typist
        }
        Thread.sleep(forTimeInterval: Self.pasteWindowPassed)
        for (key, typist) in zip(Self.between, typists) {
            Box.answer(0, try asksOnceMore(key, in: typist, said), in: typist)
            typist.magicKey()
            #expect(Box.opened(typist, over: Box.sent), "\(said), \(key.name), the answer 0, @: \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func aFieldThatTurnsOutToHoldAPasswordIsAskedNothingMore(field: Magic.Field, way: Box.Way) throws {
        for kind in [Box.Kind.browser, .both] {
            let password = try emptied(field, by: way, in: kind)
            password.host.passwordField = true
            password.host.send(.passwordField(true, focus: password.host.session.fieldSession))
            asksNothing(Self.between + Self.othersThatAreNotText, in: password, "\(field), \(kind.rawValue): \(way.rawValue), a password field")

            let secure = try emptied(field, by: way, in: kind)
            secure.host.session.services.secureInputActive = { true }
            asksNothing(Self.between + Self.othersThatAreNotText, in: secure, "\(field), \(kind.rawValue): \(way.rawValue), secure input on")
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func inAnAppOfNeitherKindTheKeysChangeNothing(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for key in Self.between {
                    let typist = try Box.written(field, trigger: trigger, input: input, before: way, in: .neither)
                    try way.happens(in: typist)
                    let said = "\(field), \(input), neither kind: \(way.rawValue)"
                    asksNothing([key], in: typist, said)
                    for id in 1...2 { Box.answer(0, (id, typist.host.session.fieldSession), in: typist) }
                    typist.magicKey()
                    #expect(Box.typedItself(typist, trigger, input, after: Box.text(in: input)), "\(said), \(key.name), \(trigger): \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func inAWebViewHostToo(field: Magic.Field, way: Box.Way) throws {
        for kind in [Box.Kind.webView, .both] {
            for key in Self.between {
                let typist = try emptied(field, by: way, in: kind)
                let said = "\(field), \(kind.rawValue): \(way.rawValue), the answer 0"
                Box.answer(0, try asksOnceMore(key, in: typist, said), in: typist)
                typist.magicKey()
                #expect(Box.opened(typist, over: Box.sent), "\(said), \(key.name), the answer 0, @: \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func withAKeyCombinationAsMagicKeyTheKeysAskTooAndItOpensItsList(field: Magic.Field, way: Box.Way) async throws {
        try await withInterfaceLanguage("en") {
            for input in Magic.inputs {
                for key in Self.between {
                    for told in Self.notZero + [[0]] {
                        func after() throws -> (typist: Box.Typist, said: String) {
                            let typist = try Box.written(field, trigger: "~", input: input, before: way, chord: Chord.chord)
                            let said = "\(field), \(input): \(way.rawValue)"
                            _ = try Box.asked(by: way, in: typist)
                            let ask = try asksOnceMore(key, in: typist, said)
                            for offset in told { Box.answer(offset, ask, in: typist) }
                            return (typist, "\(said), \(key.name), the answers \(told)")
                        }
                        let (chord, said) = try after()
                        let handled = chord.rig.press(Chord.chordKey)
                        #expect(handled && Box.opened(chord, over: Box.text(in: input)), "\(said), ⌥␣: \(chord.state)")
                        let character = try after().typist
                        character.magicKey()
                        #expect(Box.typedItself(character, "~", input, after: Box.text(in: input)), "\(said), ~: \(character.state)")
                    }
                }
            }
        }
    }
}
