import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtClipboardHistoryPasteAcceptanceTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static let commandV = TeamsAtAccessibilityCaretAsyncTests.commandV
    static let pasteWindowPassed: TimeInterval = 0.6
    static let controlTrigger = Magic.allTriggers.first { $0 == "@" } ?? Magic.allTriggers[0]

    enum Paste: String, CaseIterable, Sendable, CustomStringConvertible {
        case userCommandV = "the user's ⌘V"
        case clipboardHistoryControlV = "clipboard history's ⌃V again"

        var description: String { rawValue }
    }

    static func shown(_ shows: [Shows], _ triggers: [String]) -> [(shows: Shows, trigger: String)] {
        shows.flatMap { shows in triggers.map { (shows, $0) } }
    }

    private func takeFocusAndAsk(_ typist: Typist, _ spy: Base.Spy, _ field: Magic.Field, _ shows: Shows) throws {
        let readsBefore = spy.count
        TeamsAt.takeFocus(typist)
        try #require(spy.count > readsBefore, "the premise (taking the focus asks a read): \(field), \(shows): \(typist.state)")
    }

    private func staleHost(_ field: Magic.Field, _ shows: Shows, trigger: String, typed: String = "") throws -> (typist: Typist, spy: Base.Spy) {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text("bob")
        host.keepClipboardHistory()
        host.passesPasteKey = true
        let spy = Base.accessibility(0, in: typist)
        typist.type(typed)
        return (typist, spy)
    }

    private func pastedBob(_ paste: Paste, _ field: Magic.Field, _ shows: Shows, trigger: String,
                           typed: String = "") throws -> (typist: Typist, spy: Base.Spy) {
        let (typist, spy) = try staleHost(field, shows, trigger: trigger, typed: typed)
        let host = typist.host
        switch paste {
        case .userCommandV:
            typist.rig.press(Self.commandV)
            try #require(host.panel == nil && !typist.listOpen, "the premise (the paste is the app's): \(field), \(shows): \(typist.state)")
        case .clipboardHistoryControlV:
            typist.rig.press(FakeHost.controlV)
            try #require(host.panel?.rows.map(\.text) == ["bob"], "the premise (the panel shows bob): \(field), \(shows): \(typist.state)")
            typist.rig.press(FakeHost.controlV)
            try #require(host.pasteKeysPassed == 1 && host.panel == nil,
                         "the premise (the session posts the app's paste key): \(field), \(shows): \(host.platformActions), \(typist.state)")
        }
        host.document += "bob"
        return (typist, spy)
    }

    @Test("a paste then the key at once: the key is typed literally", arguments: Backspace.reads, Paste.allCases)
    func aPasteThenTheKeyIsItsOwn(field: Magic.Field, paste: Paste) throws {
        for (shows, trigger) in Self.shown(Shows.behind, Magic.allTriggers) {
            let (typist, spy) = try pastedBob(paste, field, shows, trigger: trigger)
            try takeFocusAndAsk(typist, spy, field, shows)
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): \(paste), accessibility 0, \(trigger): \(typist.state), asked \(spy.count) times")
        }
    }

    @Test("a paste, ⌫ at once whose read answers 0, the key: typed literally, no list",
          arguments: Backspace.reads, Paste.allCases)
    func aPasteThenBackspaceThenTheKeyIsItsOwn(field: Magic.Field, paste: Paste) throws {
        for (shows, trigger) in Self.shown(Shows.behind, Magic.allTriggers) {
            let (typist, spy) = try pastedBob(paste, field, shows, trigger: trigger)
            let readsAtPaste = spy.count
            typist.backspace()
            try #require(spy.count > readsAtPaste, "the premise (⌫ asks a read): \(field), \(shows), \(trigger): \(typist.state)")
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): \(paste), ⌫, accessibility 0, \(trigger): \(typist.state), asked \(spy.count) times")
        }
    }

    @Test("text typed before the panel, then clipboard history's paste, then the key at once: typed literally",
          arguments: Backspace.reads, Shows.behind)
    func textBeforeThenClipboardHistoryPasteThenTheKeyIsItsOwn(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let (typist, spy) = try pastedBob(.clipboardHistoryControlV, field, shows, trigger: trigger, typed: "hi ")
            try takeFocusAndAsk(typist, spy, field, shows)
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("hi bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): hi, ⌃V ⌃V, accessibility 0, \(trigger): \(typist.state), asked \(spy.count) times")
        }
    }

    @Test("a paste, more than 0.5 s, the key: the 0 is believed, the list opens (control)",
          arguments: Backspace.reads, Paste.allCases)
    func aPasteLongBeforeTheKeyOpensTheList(field: Magic.Field, paste: Paste) throws {
        for (shows, trigger) in Self.shown(Shows.behind, [Self.controlTrigger]) {
            let (typist, spy) = try pastedBob(paste, field, shows, trigger: trigger)
            Thread.sleep(forTimeInterval: Self.pasteWindowPassed)
            try takeFocusAndAsk(typist, spy, field, shows)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): \(paste), \(Self.pasteWindowPassed) s, accessibility 0: \(typist.state), asked \(spy.count) times")
        }
    }

    @Test("a paste, more than 0.5 s, ⌫ whose read answers 0, the key: the list opens (control)",
          arguments: Backspace.reads, Paste.allCases)
    func aPasteThenALateBackspaceOpensTheList(field: Magic.Field, paste: Paste) throws {
        for (shows, trigger) in Self.shown(Shows.behind, [Self.controlTrigger]) {
            let (typist, spy) = try pastedBob(paste, field, shows, trigger: trigger)
            let readsAtPaste = spy.count
            Thread.sleep(forTimeInterval: Self.pasteWindowPassed)
            typist.backspace()
            try #require(spy.count > readsAtPaste, "the premise (⌫ asks a read): \(field), \(shows): \(typist.state)")
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): \(paste), \(Self.pasteWindowPassed) s, ⌫, accessibility 0: \(typist.state)")
        }
    }
}
