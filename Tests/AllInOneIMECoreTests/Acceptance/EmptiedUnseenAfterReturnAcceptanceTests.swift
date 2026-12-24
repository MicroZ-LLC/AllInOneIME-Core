import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum AfterReturn {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Between = EmptiedUnseenKeysBetweenAcceptanceTests

    static let kept: [Box.Named] = [
        Between.backspace, ("←", TeamsAtPasteWindowLaterEventAcceptanceTests.leftArrow), ("→", FakeHost.right), ("⎋", FakeHost.escape),
    ]
    static let ending: [Box.Named] = [("↑", FakeHost.up), ("↓", FakeHost.down)]
    static let kinds: [Box.Kind] = [.browser, .both]

    static func handOn(_ way: Box.Way, in typist: Box.Typist, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let text = typist.host.document
        try way.happens(in: typist, sourceLocation: sourceLocation)
        try #require(typist.host.document == text, "the premise (the field goes on telling \(text)): \(typist.state)", sourceLocation: sourceLocation)
    }

    static func press(_ named: Box.Named, in typist: Box.Typist, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let text = typist.host.document
        let handled = typist.rig.press(named.key)
        try #require(!handled && typist.rig.idle && typist.host.document == text,
                     "the premise (\(named.name) is the app's, the field goes on telling \(text)): \(typist.state)", sourceLocation: sourceLocation)
    }

    static func returned(_ field: Magic.Field, trigger: String = "@", input: Language = .english, by way: Box.Way = .enter,
                         in kind: Box.Kind = .browser, sourceLocation: SourceLocation = #_sourceLocation) throws -> Box.Typist {
        let typist = try Box.written(field, trigger: trigger, input: input, before: way, in: kind, sourceLocation: sourceLocation)
        try handOn(way, in: typist, sourceLocation: sourceLocation)
        return typist
    }

    static func anotherAppAndBack(_ typist: Box.Typist) {
        let host = typist.host
        let (app, text) = (host.app, host.document)
        host.send(.blur)
        (host.app, host.document) = ("com.example.other", "a note")
        host.focus()
        host.send(.blur)
        (host.app, host.document) = (app, text)
        host.focus()
    }

    static func opens(_ typist: Box.Typist, over text: String, _ said: String, sourceLocation: SourceLocation = #_sourceLocation) {
        typist.magicKey()
        #expect(Box.opened(typist, over: text), "\(said), the magic key: the list wanted: \(typist.state)", sourceLocation: sourceLocation)
    }

    static func typesItself(_ typist: Box.Typist, _ trigger: String = "@", _ input: Language = .english, said: String,
                            sourceLocation: SourceLocation = #_sourceLocation) {
        let text = typist.host.document
        typist.magicKey()
        #expect(Box.typedItself(typist, trigger, input, after: text), "\(said), \(trigger): its own character wanted: \(typist.state)",
                sourceLocation: sourceLocation)
    }
}

@Suite(.serialized)
struct EmptiedUnseenAfterReturnAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic

    static let shownLate: [(typed: String, shown: String)] = [
        ("hi there", "hi ther"), ("hi there", "hi th"), ("abcdefghijk", "abc"), ("hello", "hell"), ("so I go to a", "so I go to "), ("ok", "o"),
    ]

    @Test(arguments: Box.reads, Box.Way.keys)
    func withoutAnyAnswerTheMagicKeyOpensItsListWhereTheTextWasSent(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try AfterReturn.returned(field, trigger: trigger, input: input, by: way)
                AfterReturn.opens(typist, over: Box.text(in: input), "\(field), \(input): \(way.rawValue), no answer, \(trigger)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func alsoInAnAppThatIsAWebViewHostToo(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            let typist = try AfterReturn.returned(field, input: input, by: way, in: .both)
            AfterReturn.opens(typist, over: Box.text(in: input), "\(field), \(input): \(way.rawValue), no answer")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func alsoAfterTextThatTheInputMethodPutIn(field: Magic.Field, way: Box.Way) throws {
        for (name, pick, text) in [("␣", FakeHost.space, "你好"), ("2", k("2"), "拟好"), ("⏎", FakeHost.enter, "nihao")] {
            let typist = try Box.typist(field, input: .chinese)
            typist.rig.pinyin("nihao", pick: pick)
            try #require(typist.host.document == text && typist.rig.idle, "the premise (\(text) is put in): \(typist.state)")
            try AfterReturn.handOn(way, in: typist)
            AfterReturn.opens(typist, over: text, "\(field): nihao \(name), \(way.rawValue), no answer")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func alsoAfterTextThatNobodyTypedInThisSession(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for text in ["hello", "你好", "hi ", "3", "(", "价格¥", "hello\nworld"] {
                let typist = try Box.typist(field, input: input, there: text)
                try AfterReturn.handOn(way, in: typist)
                AfterReturn.opens(typist, over: text, "\(field), \(input): \(text) was there, \(way.rawValue), no answer")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aSecondMessageAndASecondReturnToo(field: Magic.Field, way: Box.Way) throws {
        let twice = try AfterReturn.returned(field, by: way)
        try AfterReturn.handOn(way, in: twice)
        AfterReturn.opens(twice, over: Box.sent, "\(field): \(way.rawValue) \(way.rawValue), no answer")

        let second = try AfterReturn.returned(field, by: way)
        second.host.document = ""
        second.type("ok then")
        try AfterReturn.handOn(way, in: second)
        AfterReturn.opens(second, over: "ok then", "\(field): \(way.rawValue), a second message, \(way.rawValue), no answer")
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func keysThatPutNothingInMayComeBetween(field: Magic.Field, way: Box.Way) throws {
        let one = AfterReturn.kept.map { [$0] }
        let two = AfterReturn.kept.flatMap { first in AfterReturn.kept.map { [first, $0] } }
        let held = [Array(repeating: AfterReturn.Between.backspace, count: 12)]
        for keys in one + two + held {
            let typist = try AfterReturn.returned(field, by: way)
            for key in keys { try AfterReturn.press(key, in: typist) }
            AfterReturn.opens(typist, over: Box.sent, "\(field): \(way.rawValue), \(keys.map(\.name).joined(separator: " ")), no answer")
        }
    }

    @Test(arguments: Box.reads)
    func keysMayComeBetweenForEachMagicKeyAndInput(field: Magic.Field) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for key in AfterReturn.kept {
                    let typist = try AfterReturn.returned(field, trigger: trigger, input: input)
                    try AfterReturn.press(key, in: typist)
                    AfterReturn.opens(typist, over: Box.text(in: input), "\(field), \(input): ⏎, \(key.name), no answer, \(trigger)")
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func theFocusMayGoAndComeBack(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for kind in AfterReturn.kinds {
                let said = "\(field), \(input), \(kind.rawValue): \(way.rawValue)"
                let same = try AfterReturn.returned(field, input: input, by: way, in: kind)
                try AfterReturn.handOn(.focus, in: same)
                AfterReturn.opens(same, over: Box.text(in: input), "\(said), the focus went and came back, no answer")

                let other = try AfterReturn.returned(field, input: input, by: way, in: kind)
                AfterReturn.anotherAppAndBack(other)
                AfterReturn.opens(other, over: Box.text(in: input), "\(said), another app had the focus, no answer")
            }
        }
    }

    @Test(arguments: Box.reads)
    func theFocusAndKeysMayBothComeBetween(field: Magic.Field) throws {
        for key in AfterReturn.kept {
            let after = try AfterReturn.returned(field)
            AfterReturn.anotherAppAndBack(after)
            try AfterReturn.press(key, in: after)
            AfterReturn.opens(after, over: Box.sent, "\(field): ⏎, another app, \(key.name), no answer")

            let before = try AfterReturn.returned(field)
            try AfterReturn.press(key, in: before)
            AfterReturn.anotherAppAndBack(before)
            AfterReturn.opens(before, over: Box.sent, "\(field): ⏎, \(key.name), another app, no answer")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aFieldThatTellsTheLastCharactersOnlyAfterTheReturnOpensToo(field: Magic.Field, way: Box.Way) throws {
        for (typed, shown) in Self.shownLate {
            try Self.expectOpens(field, way, typed: typed, shownAtReturn: shown)
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aFieldThatToldNothingYetAtTheReturnOpensToo(field: Magic.Field, way: Box.Way) throws {
        for typed in ["k", "ok", "yes"] {
            try Self.expectOpens(field, way, typed: typed, shownAtReturn: "")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aPickedWordThatTheFieldTellsOnlyAfterTheReturnOpensToo(field: Magic.Field, way: Box.Way) throws {
        let typist = try Box.typist(field, input: .chinese, there: "我说")
        typist.rig.pinyin("nihao")
        try #require(typist.host.document == "我说你好" && typist.rig.idle, "the premise (你好 is put in): \(typist.state)")
        typist.host.document = "我说"
        try AfterReturn.handOn(way, in: typist)
        typist.host.document = "我说你好"
        AfterReturn.opens(typist, over: "我说你好", "\(field): 你好 picked, \(way.rawValue) while 我说 is told, no answer")
    }

    private static func expectOpens(_ field: Magic.Field, _ way: Box.Way, typed: String, shownAtReturn shown: String,
                                    sourceLocation: SourceLocation = #_sourceLocation) throws {
        let typist = try Box.typist(field)
        typist.type(typed)
        typist.host.document = shown
        try AfterReturn.handOn(way, in: typist, sourceLocation: sourceLocation)
        typist.host.document = typed
        AfterReturn.opens(typist, over: typed, "\(field): \(typed), \(way.rawValue) while \(String(reflecting: shown)) is told, no answer",
                          sourceLocation: sourceLocation)
    }
}
