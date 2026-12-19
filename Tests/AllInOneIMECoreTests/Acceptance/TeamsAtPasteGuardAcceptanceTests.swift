import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The Teams accessibility answer after a paste, and after text the session put in itself (0.7.9, "teams-at-ax", pass B, items
// 2 and 5 of DESIGN.md; review-27-final.md bullet 2, REPORT-r3.md reviewer point 1). Acceptance tests written by an author
// other than the fix's (AGENTS.md rule 11). The memory's own rules are in LastTypedPasteTests.
//
// Model: as TeamsAtAccessibilityCaretTests: a stale client (`FakeHost.document` is what the CLIENT tells), the stand-in for
// Accessibility (`FakeHost.accessibilityCaretOffset`) answers 0 to each read before the next key (it lags: the box is not
// empty as far as the session knows; for item 2 the text is really there). No key waits for it.
//
// Item 2 (paste guard): `LastTyped.pastedAt` survives the next character typed (`extend`) and is checked in BOTH conditions
// of the magic key (the field's own character, and `beforeRunDecides`). A paste (⌘V, ⌘⇧V, ⌃V passed on to the app) of "bob"
// in an empty box (the app pastes; the session sees no text), "a", ⌫, the magic key, all within 0.5 s, Accessibility 0:
//   expected: the key's own character after the pasted text ("bob...@"), no list. Today the list opens: the paste guard was
//   cleared by "a", and `beforeRunDecides` has no paste check.
// Item 5 (`beforeRunDecides` after the session's own text): where `LastTyped.beforeRun` was copied from text the session put in
// outside a run (dictation's final text, a suggestion row's), the Accessibility answer is not used for it:
//   a. dictation "hello" put in, "a", ⌫, the magic key, Accessibility 0: "hello...@", no list. Today the list opens.
//   b. the same with a result typed out ("42", `typeOut`: `LastTyped.committed` too). Today the list opens.
//      (`LastTyped.forget(after:)`, which the design names for a suggestion row, has no caller: a row's text goes in as a run,
//      `putIn`, and what ⌫ leaves of that run is the session's own text already: a control below passes today and after.)
//   Controls (pass today and after): "测试" told by the stale client (text of its own, not the session's), "a", ⌫, the key,
//   Accessibility 0: the list opens (TeamsAtAccessibilityCaretBeforeRunTests test 1); Accessibility 1 keeps the mid-line rule.
// Assumptions: the stale document keeps what the ⌫ took out, so the expected document is the text, the "a" the ⌫ took out (the
// client still tells it) and the key's character: the tests check the prefix, the suffix and the closed list, not the exact
// string. The window is the real clock (0.5 s): these tests take a few milliseconds between the keys.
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

    // MARK: - Item 2

    /// ⌘V "bob" in an empty box (no text the session sees), "a", ⌫, the key, Accessibility 0: after "bob", no list.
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

    // MARK: - Item 5

    private func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    /// A Teams box with nothing in it, English input, Accessibility answering 0, dictation started hands-free, "hello" heard
    /// and finished: "hello" is in the document (put in by the session, outside a run: `LastTyped.committed`).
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

    /// a. Dictation "hello" put in by the session, "a", ⌫, the key, Accessibility 0: after "hello", no list.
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

    /// b. A result ("42", a custom command's output) typed out, "a", ⌫, the key, Accessibility 0: after "42", no list.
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

    /// Control: "测试" told by the stale client (not the session's text), "a", ⌫, the key, Accessibility 0: the list opens.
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

    /// Control: dictation "hello", "a", ⌫, Accessibility 1 (real text before the caret): the key's own character as ever.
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

/// Item 5, control (passes today and after): the text a suggestion row put in goes in as a run (`putIn`), as
/// TeamsAtSuggestionRowAcceptanceTests builds it ("#70" typed, Tab puts the first row in: "#7001"), in a stale host whose
/// Accessibility answers 0: "a", ⌫, the key is the key's own character after it.
@Suite(.serialized, SuggestionsOneAtATime())
struct TeamsAtSuggestionRowPasteGuardAcceptanceTests {
    /// "#70" Tab ("#7001" put in by the row), "a", ⌫, "@", Accessibility 0: "@" after the text, no list.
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
            field.host.press(SuggestionKeys.backspace)  // the stale client keeps telling the "a"
            field.idle()
            field.press(SuggestionKeys.key("@"))
            #expect(field.host.composer.draft.isEmpty && field.rows.isEmpty && field.document.hasPrefix("#7001")
                        && field.document.hasSuffix("@"),
                    "#70 Tab a ⌫ @, accessibility 0: document \(String(reflecting: field.document)), draft \(String(reflecting: field.host.composer.draft)), rows \(field.rows.map(\.text))")
        }
    }
}
