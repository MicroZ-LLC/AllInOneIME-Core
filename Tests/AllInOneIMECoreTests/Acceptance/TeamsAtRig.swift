import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum TeamsAt {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Typist = Backspace.Typist
    typealias Shows = Backspace.Shows

    static let picks: [(name: String, key: KeyEvent)] = [("␣", FakeHost.space), ("1", k("1"))]

    static func typist(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language, there: String = "",
                       sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        if shows != .truthful { markStale(typist) }
        try Magic.check(typist.rig, types: input, sourceLocation: sourceLocation)
        if !there.isEmpty {
            typist.host.send(.passwordField(false, focus: typist.host.session.fieldSession))
            typist.host.document = there
        }
        return typist
    }

    static func markStale(_ typist: Typist) {
        let app = typist.host.app
        typist.host.session.services.staleAfterBackspace = { $0 == app }
    }

    static func takeFocus(_ typist: Typist) {
        typist.host.focus()
    }

    static func backspace(_ count: Int, in typist: Typist) {
        for _ in 0..<count { typist.backspace() }
    }

    static func play(_ steps: [String], in typist: Typist) {
        for step in steps {
            switch step {
            case "⌫": typist.backspace()
            case "↓": typist.rig.press(FakeHost.down)
            case "↑": typist.rig.press(FakeHost.up)
            case "⇥": typist.rig.press(FakeHost.tab)
            case "⎋": typist.rig.press(FakeHost.escape)
            case "⏎": typist.rig.press(FakeHost.enter)
            case "␣": typist.type(" ")
            default: typist.type(step)
            }
        }
    }

    static func typedItsOwn(_ typist: Typist, _ trigger: String, _ input: Language) -> Bool {
        typist.typedItsOwn(Magic.character(trigger, in: input))
    }

    static func said(_ steps: [String], _ trigger: String) -> String { (steps + [trigger]).joined(separator: " ") }
}
