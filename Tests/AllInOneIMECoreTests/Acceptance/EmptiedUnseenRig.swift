import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

protocol WithoutEmptiedUnseenInTheCore {}

extension WithoutEmptiedUnseenInTheCore {
    var emptiedUnseen: (String?) -> Bool {
        get { { _ in false } }
        nonmutating set {}
    }
}

extension SessionServices: WithoutEmptiedUnseenInTheCore {}

enum EmptiedUnseen {
    typealias Magic = TeamsAt.Magic
    typealias Typist = TeamsAt.Typist
    typealias Ask = (id: Int, focus: Int)
    typealias Named = (name: String, key: KeyEvent)

    static let reads: [Magic.Field] = TeamsAt.Backspace.reads
    static let sent = "hi there"
    static let picked = "你好"

    enum Kind: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case browser = "a browser"
        case webView = "a web view host"
        case both = "a browser and web view host"
        case neither = "an app of neither kind"

        var testDescription: String { rawValue }
        var emptiedUnseen: Bool { self == .browser || self == .both }
        var staleAfterBackspace: Bool { self == .webView || self == .both }
    }

    enum Way: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case enter = "⏎"
        case keypadEnter = "⌤"
        case commandEnter = "⌘⏎"
        case controlEnter = "⌃⏎"
        case click = "a click"
        case focus = "the focus"

        static let keys: [Way] = allCases.filter { $0.key != nil }
        static let inTheField: [Way] = allCases.filter { $0 != .focus }
        static let kinds: [Way] = [.enter, .click, .focus]

        var testDescription: String { rawValue }
        var isReturn: Bool { key != nil }

        var key: KeyEvent? {
            switch self {
            case .enter: FakeHost.enter
            case .keypadEnter: KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")
            case .commandEnter: KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
            case .controlEnter: KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .control)
            case .click, .focus: nil
            }
        }

        func happens(in typist: Typist, sourceLocation: SourceLocation = #_sourceLocation) throws {
            if let key {
                let handled = typist.rig.press(key)
                try #require(!handled && typist.rig.idle, "the premise (\(rawValue) is the app's): \(typist.state)",
                             sourceLocation: sourceLocation)
            } else if self == .click {
                typist.rig.clickInTheField()
            } else {
                typist.host.send(.blur)
                typist.host.focus()
            }
        }
    }

    static func typist(_ field: Magic.Field, trigger: String = "@", input: Language = .english, there: String = "",
                       in kind: Kind = .browser, chord: KeyShortcut? = nil,
                       sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: input, there: there,
                                        sourceLocation: sourceLocation)
        let app = typist.host.app
        if kind.emptiedUnseen { typist.host.session.services.emptiedUnseen = { $0 == app } }
        if kind.staleAfterBackspace { typist.host.session.services.staleAfterBackspace = { $0 == app } }
        if let chord {
            typist.rig.world.config.magicChord = chord
            typist.host.send(.configChanged)
        }
        return typist
    }

    static func text(in input: Language) -> String { input == .chinese ? picked : sent }

    static func written(_ field: Magic.Field, trigger: String = "@", input: Language = .english, before way: Way,
                        in kind: Kind = .browser, chord: KeyShortcut? = nil,
                        sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let text = text(in: input)
        let typist = try typist(field, trigger: trigger, input: input, there: way == .focus ? text : "", in: kind, chord: chord,
                                sourceLocation: sourceLocation)
        if way != .focus {
            if input == .chinese { typist.rig.pinyin("nihao") } else { typist.type(text) }
        }
        try #require(typist.host.document == text && typist.rig.idle, "the premise (\(text) is in the field): \(typist.state)",
                     sourceLocation: sourceLocation)
        try #require(typist.host.caretOffsetReads.isEmpty, "the premise (typing asks nothing): \(typist.host.caretOffsetReads)",
                     sourceLocation: sourceLocation)
        return typist
    }

    static func asked(by way: Way, in typist: Typist, sourceLocation: SourceLocation = #_sourceLocation) throws -> Ask {
        let before = typist.host.caretOffsetReads.count
        try way.happens(in: typist, sourceLocation: sourceLocation)
        let asks = typist.host.caretOffsetReads.dropFirst(before)
        #expect(asks.count == 1, "\(way.rawValue) asked \(asks.count) reads, exactly one: \(typist.state)", sourceLocation: sourceLocation)
        return try #require(asks.last, "\(way.rawValue) asked nothing: \(typist.state)", sourceLocation: sourceLocation)
    }

    static func emptied(_ field: Magic.Field, trigger: String = "@", input: Language = .english, by way: Way,
                        in kind: Kind = .browser, sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = try written(field, trigger: trigger, input: input, before: way, in: kind, sourceLocation: sourceLocation)
        answer(0, try asked(by: way, in: typist, sourceLocation: sourceLocation), in: typist)
        return typist
    }

    static func asksNothing(_ keys: [Named], in typist: Typist, _ said: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for (name, key) in keys {
            let before = typist.host.caretOffsetReads.count
            typist.rig.press(key)
            #expect(typist.host.caretOffsetReads.count == before, "\(said), \(name) asked, nothing wanted: \(typist.state)",
                    sourceLocation: sourceLocation)
        }
    }

    static func aSecondPasses(in typist: Typist) {
        typist.rig.world.lastButton = typist.rig.world.lastButton.map { $0 - 1 }
    }

    static func answer(_ offset: Int?, _ ask: Ask, in typist: Typist) {
        typist.host.send(.caretOffset(offset, id: ask.id, focus: ask.focus))
    }

    static func opened(_ typist: Typist, over text: String) -> Bool {
        typist.listOpen && typist.host.document == text
    }

    static func expect(opens: Bool, _ typist: Typist, _ trigger: String, _ input: Language = .english, over text: String,
                       _ said: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(opens ? opened(typist, over: text) : typedItself(typist, trigger, input, after: text),
                "\(said), \(trigger), the list wanted \(opens): \(typist.state)", sourceLocation: sourceLocation)
    }

    static func typedItself(_ typist: Typist, _ trigger: String, _ input: Language = .english, after text: String) -> Bool {
        TeamsAt.typedItsOwn(typist, trigger, input) && typist.host.document == text + Magic.character(trigger, in: input)
    }
}
