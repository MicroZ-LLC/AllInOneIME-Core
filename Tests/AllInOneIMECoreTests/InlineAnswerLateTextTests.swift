import Foundation
import Testing

@testable import AllInOneIMECore
@testable import AllInOneIMETestSupport

@Suite struct InlineAnswerLateTextTests {
    struct App: Sendable, CustomTestStringConvertible {
        var toldLate: Int, readLate: Int, corrects: Bool
        var testDescription: String { "told \(toldLate) late, read \(readLate) late\(corrects ? ", corrects what is typed" : "")" }

        static let all = [false, true].flatMap { corrects in
            [(0, 0), (0, 1), (1, 0), (1, 1), (1, 2), (2, 2), (2, 3)].map { App(toldLate: $0, readLate: $1, corrects: corrects) }
        }

        func shown(_ states: [String], late: Int) -> FieldText {
            let text = states[max(0, states.count - 1 - late)]
            guard corrects else { return FieldText(before: text, after: "") }
            let corrected = text.replacingOccurrences(of: "\"", with: "“").replacingOccurrences(of: "--", with: "—")
                .replacingOccurrences(of: "my email", with: "My email").replacingOccurrences(of: "link:", with: "Link:")
            return FieldText(before: corrected, after: "")
        }
    }

    static func rig(suggests: String = " and more.") -> InlineAnswerSessionTests.Rig {
        InlineAnswerSessionTests().rig(wantedOnly: true, suggests: suggests, services: {
            $0.accountMail = { "li@example.com" }
            $0.clipboardHistory = ClipboardHistoryServices(
                state: { .recording }, items: { [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)] })
        })
    }

    static func press(_ keys: [KeyEvent], _ r: InlineAnswerSessionTests.Rig, _ app: App, _ states: Locked<[String]>) {
        for key in keys {
            var context = r.host.context(wantedFor: key)
            if context.read.contains(.text) { context.text = app.shown(states.withLock { $0 }, late: app.toldLate) }
            if let text = key.printableText { states.withLock { $0.append($0[$0.count - 1] + text) } }
            r.host.press(key, with: context)
        }
    }

    static func typed(_ text: String, in app: App) -> InlineAnswerSessionTests.Rig {
        let r = rig(), states = Locked(initialState: [""])
        r.start()
        r.host.reading = FakeHost.FieldReads(
            context: { [host = r.host] in
                var context = host.context
                context.text = app.shown(states.withLock { $0 }, late: app.readLate)
                return context
            }, text: { _ in nil })
        press(text.map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }, r, app, states)
        r.clock.advance(0.7)
        if r.host.ghost == nil { r.pauseEnds() }
        press([InlineAnswerSessionTests.tab], r, app, states)
        return r
    }

    static let asked = [
        ("my email is", " li@example.com"), ("my email is ", "li@example.com"), ("hi, my email is ", "li@example.com"), ("link:", " https://example.com/a"),
        ("she said \"my email is ", "li@example.com"), ("so -- my email is ", "li@example.com"), ("link: ", "https://example.com/a"), ("我的邮箱是 ", "li@example.com"), ("we walked 5 miles", " (8 km)"),
        ("1+1000000=", "1000001"), ("1+2=", "3"), ("2+1111111=", "1111113"),
    ]

    @Test(arguments: asked, App.all) func tabPutsInOneSpaceHoweverLateTheAppTellsItsText(_ asked: (String, String), app: App) async {
        await withInterfaceLanguage("en") { #expect(Self.typed(asked.0, in: app).host.document == asked.0 + asked.1) }
    }

    @Test(arguments: [0, 1, 2], [false, true]) func aPauseWhoseTextWasLateDoesNotKeepTheAnswerAway(late: Int, corrects: Bool) async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(suggests: "s here"), app = App(toldLate: 0, readLate: late, corrects: corrects), typed = Locked(initialState: [""])
            r.start()
            r.host.reading = FakeHost.FieldReads(
                context: { [host = r.host] in
                    var context = host.context
                    context.text = app.shown(typed.withLock { $0 }, late: app.readLate)
                    return context
                }, text: { _ in nil })
            let keys = "my email is".map { $0 == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String($0)) }
            Self.press(keys.dropLast(), r, app, typed)
            r.pauseEnds()
            #expect(r.host.ghost == "s here")
            var context = r.host.context(wantedFor: keys[keys.count - 1])
            context.text = nil
            typed.withLock { $0.append("my email is") }
            r.host.press(keys[keys.count - 1], with: context)
            if r.host.ghost != " li@example.com" { r.pauseEnds() }
            #expect(r.host.ghost == " li@example.com")
        }
    }

    @Test(arguments: App.all) func theMailDoesNotComeOnceTheSentenceGoesOn(app: App) async {
        await withInterfaceLanguage("en") {
            let document = Self.typed("my email is a ", in: app).host.document
            #expect(!document.contains("@"), "\(document)")
        }
    }

    @Test(arguments: App.all) func anAnswerThatEndsBeforeTheSpaceDoesNotComeBackAfterIt(app: App) async {
        await withInterfaceLanguage("en") {
            let document = Self.typed("we walked 5 miles ", in: app).host.document
            #expect(!document.contains("km"), "\(document)")
        }
    }
}
