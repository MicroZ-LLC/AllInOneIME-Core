import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtClickReturnAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    enum Order: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case pointerFirst, focusFirst
        var testDescription: String { rawValue }
    }

    enum Click: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case event, system
        var testDescription: String { rawValue }
    }

    struct Way: Sendable, CustomTestStringConvertible {
        let field: Magic.Field
        let shows: Shows
        let order: Order
        let click: Click
        var testDescription: String { "\(field), \(shows), \(order), \(click)" }
        static let all: [Way] = Backspace.reads.flatMap { field in
            Shows.behind.flatMap { shows in
                Order.allCases.flatMap { order in Click.allCases.map { Way(field: field, shows: shows, order: order, click: $0) } }
            }
        }
    }

    static let placeholder = "Type a message\n"

    static func comeBackByClick(_ typist: Typist, returning: String, caret: Int? = nil, order: Order, click: Click) {
        let host = typist.host
        let app = host.app
        func press() {
            if click == .event { typist.rig.clickInTheField() } else { typist.rig.world.button() }
        }
        host.send(.blur)
        host.app = "com.example.other"
        host.document = "other app's text"
        host.caretOffset = nil
        host.focus()
        if order == .pointerFirst { press() }
        host.send(.blur)
        host.app = app
        host.document = returning
        host.caretOffset = caret
        host.focus()
        if order == .focusFirst { press() }
    }

    static func comeBackBySwitch(_ typist: Typist, returning: String, caret: Int? = nil) {
        TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: returning)
        typist.host.caretOffset = caret
    }

    static func clicked(_ field: Magic.Field, _ shows: Shows, _ steps: [String], trigger: String, input: Language,
                        order: Order, click: Click, there: String = "") throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input, there: there)
        TeamsAt.play(steps, in: typist)
        comeBackByClick(typist, returning: typist.host.document, order: order, click: click)
        try Magic.check(typist.rig, types: input)
        typist.magicKey()
        return typist
    }

    @Test(arguments: Way.all)
    func pinyinThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for (name, _) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let steps = ["nihao", name == "1" ? "1" : "␣", "⌫", "⌫"]
                let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .chinese, order: order, click: click)
                #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
            }
        }
    }

    @Test(arguments: Way.all)
    func englishThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let steps = ["hello", "⌫", "⌫", "⌫", "⌫", "⌫"]
            let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .english, order: order, click: click)
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
        }
    }

    @Test(arguments: Way.all)
    func severalPicksThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let steps = ["nihao", "␣", "hao", "␣", "⌫", "⌫", "⌫"]
            let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .chinese, order: order, click: click)
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
        }
    }

    @Test(arguments: Way.all)
    func aClipboardRowThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let host = typist.host
            host.send(.passwordField(false, focus: host.session.fieldSession))
            host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
            host.clipboard = .text("cd")
            host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
            host.keepClipboardHistory()
            typist.rig.press(FakeHost.controlV)
            try #require(host.panel?.rows.first?.text == "cd", "\(field), \(shows): \(typist.state)")
            typist.rig.press(FakeHost.enter)
            try #require(host.document == "cd", "\(field), \(shows): \(typist.state)")
            TeamsAt.backspace(2, in: typist)
            Self.comeBackByClick(typist, returning: host.document, order: order, click: click)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): ⌃V ⏎ ⌫ ⌫ [click back] \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Way.all)
    func aFreshBoxClickedBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for told in ["", Self.placeholder] {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                Self.comeBackByClick(typist, returning: told, caret: told.isEmpty ? nil : 0, order: order, click: click)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): fresh box tells \(String(reflecting: told)) [click back] \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Way.all)
    func anEmptiedBoxTellingThePlaceholderTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
            TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
            Self.comeBackByClick(typist, returning: Self.placeholder, caret: 0, order: order, click: click)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): nihao ␣ ⌫ ⌫ [click back, placeholder] \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Way.all)
    func realTextBeforeTheCaretTheKeyIsItsOwn(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
            TeamsAt.play(["hi", "1"], in: typist)
            try #require(typist.host.document == "hi", "\(field), \(shows): \(typist.state)")
            Self.comeBackByClick(typist, returning: "hi", order: order, click: click)
            typist.magicKey()
            let own = Magic.character(trigger, in: .chinese)
            #expect(typist.host.document == "hi" + own && TeamsAt.typedItsOwn(typist, trigger, .chinese),
                    "\(field), \(shows), \(order), \(click): hi 1 [click back] \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Way.all)
    func textOfItsOwnBeforeTheDeletedRunTheKeyIsItsOwn(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let steps = ["nihao", "␣", "⌫", "⌫"]
            let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .chinese, order: order, click: click, there: "ab")
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows), \(order), \(click): ab there, \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func theClickDoesWhatTheSwitchDoes(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "ab")
            TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
            Self.comeBackBySwitch(typist, returning: typist.host.document)
            try Magic.check(typist.rig, types: .chinese)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): ab there, nihao ␣ ⌫ ⌫ [⌘Tab] \(trigger): \(typist.state)")
        }
    }
}
