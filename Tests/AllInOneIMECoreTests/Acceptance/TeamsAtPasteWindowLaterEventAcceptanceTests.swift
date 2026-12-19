import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtPasteWindowLaterEventAcceptanceTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static let commandV = TeamsAtAccessibilityCaretAsyncTests.commandV
    static let leftArrow = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let pasteWindowPassed: TimeInterval = 0.6

    enum LaterEvent: String, CaseIterable, Sendable, CustomStringConvertible {
        case backspaceOnEmptyRun = "⌫ on an empty run"
        case leftArrow = "←"
        case heardClick = "a heard click"

        var description: String { rawValue }

        func happens(in typist: Typist) {
            switch self {
            case .backspaceOnEmptyRun: typist.backspace()
            case .leftArrow: typist.rig.press(TeamsAtPasteWindowLaterEventAcceptanceTests.leftArrow)
            case .heardClick: typist.rig.clickInTheField()
            }
        }
    }

    private func pastedBob(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> (typist: Typist, spy: Base.Spy) {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text("bob")
        let spy = Base.accessibility(0, in: typist)
        typist.rig.press(Self.commandV)
        try #require(host.panel == nil && !typist.listOpen,
                     "the premise (the paste is the app's): \(field), \(shows), \(trigger): \(typist.state)")
        host.document += "bob"
        return (typist, spy)
    }

    @Test("a paste then the key at once: the guard keeps the key its own (baseline)", arguments: Backspace.reads, Shows.behind)
    func aPasteThenTheKeyIsItsOwn(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let (typist, _) = try pastedBob(field, shows, trigger: trigger)
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): paste bob, accessibility 0, \(trigger): \(typist.state)")
        }
    }

    static let controlTrigger = Magic.allTriggers.first { $0 == "@" } ?? Magic.allTriggers[0]

    static func shown(_ shows: [Shows], _ triggers: [String]) -> [(shows: Shows, trigger: String)] {
        shows.flatMap { shows in triggers.map { (shows, $0) } }
    }

    @Test("a paste, a later event within the paste window whose read answers 0, the key: typed literally, no list",
          arguments: Backspace.reads, LaterEvent.allCases)
    func aLaterEventWithinThePasteWindowKeepsTheKeyItsOwn(field: Magic.Field, event: LaterEvent) throws {
        for (shows, trigger) in Self.shown(Shows.behind, Magic.allTriggers) {
            let (typist, spy) = try pastedBob(field, shows, trigger: trigger)
            let readsAtPaste = spy.count
            event.happens(in: typist)
            try #require(spy.count > readsAtPaste, "the premise (\(event) asks a read): \(field), \(shows), \(trigger): \(typist.state)")
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): paste bob, \(event), accessibility 0, \(trigger): \(typist.state), asked \(spy.count) times")
        }
    }

    @Test("a paste, a later event after the paste window whose read answers 0, the key: the list opens (control)",
          arguments: Backspace.reads, [LaterEvent.backspaceOnEmptyRun, LaterEvent.leftArrow])
    func aLaterEventAfterThePasteWindowOpensTheList(field: Magic.Field, event: LaterEvent) throws {
        for (shows, trigger) in Self.shown(Shows.behind, [Self.controlTrigger]) {
            let (typist, spy) = try pastedBob(field, shows, trigger: trigger)
            let readsAtPaste = spy.count
            Thread.sleep(forTimeInterval: Self.pasteWindowPassed)
            event.happens(in: typist)
            try #require(spy.count > readsAtPaste, "the premise (\(event) asks a read): \(field), \(shows), \(trigger): \(typist.state)")
            typist.magicKey()
            #expect(typist.listOpen,
                    "\(field), \(shows): paste bob, \(Self.pasteWindowPassed) s, \(event), accessibility 0, \(trigger): \(typist.state)")
        }
    }
}
