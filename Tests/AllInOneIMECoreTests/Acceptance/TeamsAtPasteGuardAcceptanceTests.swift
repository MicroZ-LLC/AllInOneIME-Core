import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtPasteGuardAcceptanceTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Voice = TeamsAtAccessibilityCaretPutInTests.Voice

    static let commandV = TeamsAtAccessibilityCaretAsyncTests.commandV
    static let commandShiftV = KeyEvent(keyCode: 0x09, characters: "V", charactersIgnoringModifiers: "V", modifiers: [.command, .shift])
    static let pastes: [(name: String, key: KeyEvent)] = [("⌘V", commandV), ("⌘⇧V", commandShiftV), ("⌃V", FakeHost.controlV)]

    @Test(arguments: Backspace.reads, Shows.behind)
    func aPasteThenALetterAndBackspaceTheKeyIsItsOwn(field: Magic.Field, shows: Shows) throws {
        for (name, paste) in Self.pastes {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
                let host = typist.host
                host.send(.passwordField(false, focus: host.session.fieldSession))
                host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
                host.clipboard = .text("bob")
                let spy = Base.accessibility(0, in: typist)
                typist.rig.press(paste)
                try #require(host.panel == nil && !typist.listOpen,
                             "the premise (the paste is the app's): \(field), \(shows), \(name): \(typist.state)")
                host.document += "bob"
                typist.type("a")
                typist.backspace()
                typist.magicKey()
                #expect(host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                        "\(field), \(shows): \(name) bob, a, ⌫, accessibility 0, \(trigger): \(typist.state), asked \(spy.count) times")
            }
        }
    }

    private func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    private func dictated(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
        Base.accessibility(0, in: typist)
        TeamsAt.takeFocus(typist)
        var voice = Voice(typist)
        voice.tapPair()
        let id = try #require(voice.starts.last, "no dictation started: \(typist.host.platformActions)")
        typist.host.send(.voice(.text("hello", id: id)))
        voice.tapPair()
        typist.host.send(.voice(.finished("hello", id: id)))
        try #require(typist.host.document == "hello", "the premise: \(field), \(shows), \(trigger): \(typist.state)")
        return typist
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func dictationThenALetterAndBackspaceTheKeyIsItsOwn(field: Magic.Field, shows: Shows) async throws {
        try await voiceOn {
            for trigger in Magic.allTriggers {
                let typist = try dictated(field, shows, trigger: trigger)
                typist.type("a")
                typist.backspace()
                typist.magicKey()
                #expect(typist.host.document.hasPrefix("hello") && TeamsAt.typedItsOwn(typist, trigger, .english),
                        "\(field), \(shows): dictation hello, a, ⌫, accessibility 0, \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aResultTypedOutThenALetterAndBackspaceTheKeyIsItsOwn(field: Magic.Field, shows: Shows) async throws {
        try await withInterfaceLanguage("en") {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
                typist.rig.world.config.typeOut = true
                typist.host.session.services.programInstalled = { _ in true }
                typist.host.session.services.runProgram = { _, _ in
                    AsyncThrowingStream { continuation in
                        continuation.yield(ConversionUpdate(result: ConversionResult(versions: [CandidateLine("42")]), rawText: "42",
                                                            isFinal: true, elapsed: 0.1, firstTokenLatency: nil, fromCache: false))
                        continuation.finish()
                    }
                }
                typist.host.send(.configChanged)
                Base.accessibility(0, in: typist)
                TeamsAt.takeFocus(typist)
                typist.magicKey()
                typist.host.type("js")
                typist.rig.press(FakeHost.tab)
                typist.host.composer.setInputMode(.english)
                typist.host.type("6*7")
                typist.rig.press(FakeHost.enter)
                try #require(typist.host.settle { typist.host.composer.phase == .choosing }, "the premise: no result: \(typist.state)")
                typist.rig.press(FakeHost.enter)
                try #require(typist.host.document == "42" && typist.host.typedOut == ["42"],
                             "the premise: the result is typed out: \(typist.host.typedOut), \(typist.state)")
                typist.type("a")
                typist.backspace()
                typist.magicKey()
                #expect(typist.host.document.hasPrefix("42") && TeamsAt.typedItsOwn(typist, trigger, .english),
                        "\(field), \(shows): result 42 typed out, a, ⌫, accessibility 0, \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func textTheClientToldStillOpensTheList(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english, there: "测试")
            Base.accessibility(0, in: typist)
            typist.type("a")
            typist.backspace()
            typist.magicKey()
            #expect(typist.listOpen && !typist.host.document.hasSuffix(Magic.character(trigger, in: .english)),
                    "\(field), \(shows): 测试 told, a, ⌫, accessibility 0, \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func dictationThenAccessibilityNotZeroKeepsTheMidLineRule(field: Magic.Field, shows: Shows) async throws {
        try await voiceOn {
            for trigger in Magic.allTriggers {
                let typist = try dictated(field, shows, trigger: trigger)
                Base.accessibility(1, in: typist)
                typist.type("a")
                typist.backspace()
                typist.magicKey()
                #expect(typist.host.document.hasPrefix("hello") && TeamsAt.typedItsOwn(typist, trigger, .english),
                        "\(field), \(shows): dictation hello, a, ⌫, accessibility 1, \(trigger): \(typist.state)")
            }
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct TeamsAtSuggestionRowPasteGuardAcceptanceTests {
    @Test func aSuggestionRowsRunThenALetterAndBackspaceTheKeyIsItsOwn() async throws {
        try await withInterfaceLanguage("en") {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            let (host, app) = (field.host, field.host.app)
            host.session.services.staleAfterBackspace = { $0 == app }
            host.send(.passwordField(false, focus: host.session.fieldSession))
            host.accessibilityCaretOffset = { _ in 0 }
            field.type("#70")
            try #require(field.waitForIssues(["#7001", "#7002", "#7090"]), "\(field.issuesShown)")
            try #require(field.press(SuggestionKeys.tab) && field.document == "#7001", "\(field.document)")
            field.press(SuggestionKeys.key("a"))
            field.host.press(SuggestionKeys.backspace)
            field.idle()
            field.press(SuggestionKeys.key("@"))
            #expect(field.host.composer.draft.isEmpty && field.rows.isEmpty && field.document.hasPrefix("#7001")
                        && field.document.hasSuffix("@"),
                    "#70 Tab a ⌫ @, accessibility 0: document \(String(reflecting: field.document)), draft \(String(reflecting: field.host.composer.draft)), rows \(field.rows.map(\.text))")
        }
    }
}
