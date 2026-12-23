import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadSlacksEmptyBoxAcceptanceTests {
    typealias MagicKey = SelectionReadRig.MagicKey
    typealias Failure = FailedCommandKeepsUnreadSelectionAcceptanceTests.Failure

    struct Place: Sendable, CustomTestStringConvertible {
        let document: String
        let selection: Range<Int>

        static let slack = Place(document: "\n", selection: 0..<1)
        static let firstCharacter = Place(document: "done", selection: 0..<1)
        static let laterCharacters = [Place(document: "abc d", selection: 4..<5), Place(document: "ab", selection: 1..<2)]
        static let twoCharacters = Place(document: "ok", selection: 0..<2)
        static let blanks = [Place(document: "one   two", selection: 3..<6), Place(document: "Hi\n\nBob", selection: 2..<4),
                             Place(document: "a b", selection: 1..<2)]

        var testDescription: String { "\(selection) in \(document.debugDescription)" }

        func holding(_ words: String) -> String {
            (document as NSString).replacingCharacters(in: NSRange(selection), with: words)
        }
    }

    enum Ending: CaseIterable, Sendable {
        case gaveUp, answered, left, home

        static let unread: [Ending] = [.gaveUp, .left, .home]

        func end(_ box: Box) {
            switch self {
            case .gaveUp: box.host.selectionReadsGiveUp()
            case .answered: box.host.answerFieldReads()
            case .left: box.press(SelectionReadRig.left)
            case .home: box.press(KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}"))
            }
        }
    }

    enum Leaving: CaseIterable, Sendable {
        case escape, shiftReturn, click, commit

        func leave(_ box: Box) {
            switch self {
            case .escape: box.press(FakeHost.escape)
            case .shiftReturn: box.press(shiftEnterKey)
            case .click: box.host.send(.pointerDown)
            case .commit: box.host.send(.commit)
            }
        }
    }

    struct Box {
        let host: FakeHost
        let place: Place

        init(_ place: Place = .slack, _ magicKey: MagicKey = .at, actionKey: ActionKey = .enter) {
            var config = Config.default
            config.uiLanguage = "en"
            config.provider = .apple
            config.claudeInBackground = false
            config.actionKey = actionKey
            config.outputLanguages = [.english]
            config.customCommands = [FailedCommandKeepsUnreadSelectionAcceptanceTests.program]
            if magicKey == .combination {
                config.magicChord = GearKeepsTextAcceptanceTests.chord
            } else {
                config.commandTrigger = magicKey.rawValue
            }
            let fixed = config
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: OneAtKeyAloneTests.Model()),
                                           loadSettings: { fixed })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            (host, self.place) = (FakeHost(services: services), place)
            host.app = BlankSelectionAcceptanceTests.slack
            host.focus()
            host.composer.setInputMode(.english)
            (host.document, host.selection, host.selectionReadsWait) = (place.document, place.selection, true)
            host.press(magicKey.event, with: context(follows: true))
            #expect(host.composer.oneAt != nil && host.composer.selectionPending, "the premise: a read goes on")
        }

        func context(follows: Bool = false) -> FieldContext {
            var told = host.context
            (told.selection, told.selectionFollows) = (nil, follows)
            return told
        }

        @discardableResult
        func press(_ key: KeyEvent) -> Bool { host.press(key, with: context()) }

        func clickTheGear() { host.send(.openSettings) }

        func type(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
            let start = host.composer.draft
            for character in text { press(character == " " ? FakeHost.space : k(String(character))) }
            try #require(host.composer.selectionPending && host.composer.draft == start + text, "the premise: the read goes on: \(shown)",
                         sourceLocation: sourceLocation)
        }

        func type(_ text: String, thenEndingTheReadBy ending: Ending, sourceLocation: SourceLocation = #_sourceLocation) throws {
            try self.type(text, sourceLocation: sourceLocation)
            let draft = host.composer.draft
            ending.end(self)
            try #require(!host.composer.selectionPending && host.composer.selection == nil && host.composer.draft == draft,
                         "the premise: the read is over, no text was read: \(shown)", sourceLocation: sourceLocation)
        }

        func fail(_ failure: Failure, sourceLocation: SourceLocation = #_sourceLocation) throws {
            press(optionSpace)
            let failed = host.settle(timeout: 20) { if case .failed = host.composer.phase { true } else { false } }
            try #require(failed && host.composer.failureFixedIn == failure.opens.first ?? nil, "the premise: the command failed: \(shown)",
                         sourceLocation: sourceLocation)
        }

        var shown: String {
            "document \(host.document.debugDescription), draft \(host.composer.draft), \(host.composer.phase), rows \(host.panel?.rows.map(\.text) ?? [])"
        }

        func expectClosed(opening settings: [SettingsPlace?] = [], _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.panel == nil && host.marked.isEmpty, "\(note): \(shown)", sourceLocation: sourceLocation)
            #expect(!host.composer.isComposing && host.composer.phase == .idle, "\(note): \(shown)", sourceLocation: sourceLocation)
            #expect(host.settingsOpened == settings, "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        }

        func expectHolds(_ words: String, opening settings: [SettingsPlace?] = [], _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let (held, expected) = (host.document, place.holding(words))
            #expect(held.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines),
                    "\(note): \(shown)", sourceLocation: sourceLocation)
            expectClosed(opening: settings, note, sourceLocation: sourceLocation)
        }

        func expectUntouched(opening settings: [SettingsPlace?] = [], _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.document == place.document && host.selection == place.selection, "\(note): \(shown)", sourceLocation: sourceLocation)
            expectClosed(opening: settings, note, sourceLocation: sourceLocation)
        }

        func expectEscSays(_ words: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let hint = host.panel?.hints.first { $0.key == "Esc" }?.text
            #expect(hint == words, "\(note): \(hint ?? "nothing")", sourceLocation: sourceLocation)
            let footer = host.panel?.footer ?? ""
            #expect(footer.hasSuffix(" · Esc \(words)"), "\(note): \(footer)", sourceLocation: sourceLocation)
        }
    }

    static let sentences = ["tr hello", "settingsx"]
    static let shortWords = ["hello", "settings"]

    @Test(arguments: MagicKey.allCases, Ending.allCases)
    func theWordsTypedGoInAsTyped(magicKey: MagicKey, ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for leaving in Leaving.allCases {
                let box = Box(.slack, magicKey)
                try box.type("tr hello", thenEndingTheReadBy: ending)
                leaving.leave(box)
                box.expectHolds(magicKey.rawValue + "tr hello", "\(leaving)")
            }
        }
    }

    @Test(arguments: [Leaving.click, .commit], MagicKey.allCases)
    func aClickOrACommitWhileTheReadGoesOnKeepsTheWords(leaving: Leaving, magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["", "hello", "tr hello"] {
                let box = Box(.slack, magicKey)
                try box.type(typed)
                leaving.leave(box)
                box.expectHolds(magicKey.rawValue + typed, "\"\(typed)\", at once")
                box.host.answerFieldReads()
                box.expectHolds(magicKey.rawValue + typed, "\"\(typed)\", after the late answer")
            }
        }
    }

    @Test(arguments: Failure.allCases, Ending.allCases)
    func returnAfterAFailedCommandPutsTheWordsIn(_ failure: Failure, ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            let box = Box(actionKey: .optionSpace)
            try box.type(failure.command + " hello", thenEndingTheReadBy: ending)
            try box.fail(failure)
            #expect(box.press(FakeHost.enter))
            box.expectHolds("hello", opening: failure.opens, "Return")
        }
    }

    @Test(arguments: MagicKey.allCases)
    func theRightArrowAfterTheSentencePutsItInAndGoesToTheApp(magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for ending in [Ending.gaveUp, .answered] {
                let box = Box(.slack, magicKey)
                try box.type("tr hello", thenEndingTheReadBy: ending)
                #expect(!box.press(FakeHost.right), "\(ending): the key didn't reach the app")
                box.expectHolds(magicKey.rawValue + "tr hello", "\(ending)")
            }
        }
    }

    @Test(arguments: MagicKey.allCases, Ending.allCases)
    func theGearPutsTheSentenceInAndOpensTheSettings(magicKey: MagicKey, ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for sentence in Self.sentences {
                let box = Box(.slack, magicKey)
                try box.type(sentence, thenEndingTheReadBy: ending)
                box.clickTheGear()
                box.expectHolds(magicKey.rawValue + sentence, opening: [nil], sentence)
            }
        }
    }

    @Test(arguments: [Ending.gaveUp, .answered])
    func theGearWaitsForTheReadAndThenPutsTheSentenceIn(ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for sentence in Self.sentences {
                let box = Box()
                try box.type(sentence)
                box.clickTheGear()
                #expect(box.host.composer.selectionPending && box.host.settingsOpened.isEmpty, "\(sentence): the gear didn't wait")
                #expect(box.host.document == box.place.document && box.host.panel != nil, "\(sentence), while it waits: \(box.shown)")
                ending.end(box)
                box.expectHolds("@" + sentence, opening: [nil], sentence)
            }
        }
    }

    @Test(arguments: [false, true])
    func theGearDropsTheSentenceWhereTheFirstCharacterIsSelected(clickedAfterTheRead: Bool) async throws {
        try await withInterfaceLanguage("en") {
            for sentence in Self.sentences {
                let box = Box(.firstCharacter)
                try box.type(sentence)
                if clickedAfterTheRead {
                    box.host.answerFieldReads()
                    try #require(box.host.composer.selection?.text == "d", "the premise: the text was read: \(box.shown)")
                }
                box.clickTheGear()
                box.host.answerFieldReads()
                box.expectUntouched(opening: [nil], sentence)
            }
        }
    }

    @Test(arguments: Ending.allCases)
    func theGearDropsAShortWord(ending: Ending) async throws {
        try await withInterfaceLanguage("en") {
            for word in Self.shortWords {
                let box = Box()
                try box.type(word, thenEndingTheReadBy: ending)
                box.clickTheGear()
                box.expectUntouched(opening: [nil], word)
            }
        }
    }

    @Test func theHintSaysWhatEscDoesWhileTheReadGoesOn() async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["hello", "tr hello"] {
                let slack = Box()
                try slack.type(typed)
                slack.expectEscSays("as typed", typed)
                slack.press(FakeHost.escape)
                slack.host.selectionReadsGiveUp()
                slack.expectHolds("@" + typed, typed)
                for place in Place.laterCharacters + [.twoCharacters] {
                    let box = Box(place)
                    try box.type(typed)
                    box.expectEscSays("cancel, the selection stays", "\(place.testDescription), \(typed)")
                    box.press(FakeHost.escape)
                    box.host.selectionReadsGiveUp()
                    box.expectUntouched("\(place.testDescription), \(typed)")
                }
            }
            let alone = Box()
            alone.expectEscSays("cancel", "the magic key alone")
            alone.press(FakeHost.escape)
            alone.host.selectionReadsGiveUp()
            alone.expectUntouched("the magic key alone")
        }
    }

    static func expectLeftAlone(_ place: Place, after ending: Ending) throws {
        for leaving in Leaving.allCases {
            let box = Box(place)
            try box.type("tr hello", thenEndingTheReadBy: ending)
            leaving.leave(box)
            box.expectUntouched("\(leaving)")
        }
        for failure in Failure.allCases {
            let box = Box(place, actionKey: .optionSpace)
            try box.type(failure.command + " hello", thenEndingTheReadBy: ending)
            try box.fail(failure)
            #expect(box.press(FakeHost.enter))
            box.expectUntouched(opening: failure.opens, "\(failure), Return")
        }
        guard ending == .gaveUp else { return }
        for leaving in Leaving.allCases {
            let box = Box(place)
            try box.type("tr hello")
            leaving.leave(box)
            ending.end(box)
            box.expectUntouched("\(leaving) before the read gives up")
        }
        let box = Box(place)
        try box.type("tr hello", thenEndingTheReadBy: ending)
        #expect(!box.press(FakeHost.right), "the right arrow didn't reach the app")
        box.expectUntouched("the right arrow")
    }

    @Test(arguments: Place.laterCharacters, Ending.unread)
    func oneSelectedCharacterThatIsNotTheFirstIsLeftAlone(place: Place, ending: Ending) async throws {
        try await withInterfaceLanguage("en") { try Self.expectLeftAlone(place, after: ending) }
    }

    @Test(arguments: Ending.unread)
    func aSelectedTextOfTwoCharactersIsLeftAlone(ending: Ending) async throws {
        try await withInterfaceLanguage("en") { try Self.expectLeftAlone(.twoCharacters, after: ending) }
    }

    @Test(arguments: Place.blanks)
    func whereOnlyBlanksAreSelectedTheWordsGoIn(place: Place) async throws {
        try await withInterfaceLanguage("en") {
            for leaving in Leaving.allCases {
                let box = Box(place)
                try box.type("tr hello", thenEndingTheReadBy: .answered)
                leaving.leave(box)
                box.expectHolds("@tr hello", "\(leaving)")
            }
        }
    }

    @Test(arguments: Place.blanks, MagicKey.allCases)
    func whereOnlyBlanksAreSelectedTheGearKeepsTheSentence(place: Place, magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for sentence in Self.sentences {
                let box = Box(place, magicKey)
                try box.type(sentence, thenEndingTheReadBy: .answered)
                box.clickTheGear()
                box.expectHolds(magicKey.rawValue + sentence, opening: [nil], sentence)
            }
        }
    }
}
