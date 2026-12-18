import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Plan row 14 (G9), the range math as a field's session meets it (see RangeFuzzTests.swift): a session in a focused
// field, in English or Chinese (a stand-in pinyin engine), gets keys whose field context is made up (a selected range and
// a selection's text that don't agree, ranges past the end, near Int.max or below 0, before-caret text of several
// characters or half a surrogate pair, the text around the caret in any form), answers to its reads of the field and of
// the selection just as made up, and a shell's panel events with any number (`pick`, `scroll`, `delete`, `handoff`,
// `placeCaret`). It never traps. No AI request leaves: the converter's requests go to a stub, autocomplete is off.
//
// Each run is in a child process (an exit test): a trap fails the test with the case and its input (FuzzKit.swift).

struct SessionFuzzTests {
    static let regularCases = 600

    enum Step: CustomStringConvertible {
        case key(KeyEvent, FieldContext)
        case event(SessionEvent)
        case settle

        var description: String {
            switch self {
            case let .key(key, context): return "key \(key.characters.debugDescription) mods \(key.modifiers.rawValue) with \(context)"
            case let .event(event): return "event \(event)"
            case .settle: return "settle"
            }
        }
    }

    struct Case: CustomStringConvertible {
        var chinese: Bool
        var document: String
        var steps: [Step]
        var description: String { "chinese \(chinese) document \(document.debugDescription) steps:\n  " + steps.map(\.description).joined(separator: "\n  ") }
    }

    static let keys: [KeyEvent] = {
        let letters = "abcdehilmnoprstuwxyz1234567890.,;'/-=[]".map { KeyEvent(keyCode: 0, characters: String($0)) }
        return letters + [FakeHost.at, FakeHost.at, FakeHost.at, FakeHost.space, FakeHost.space, FakeHost.tab, FakeHost.enter,
                          FakeHost.escape, FakeHost.controlV, FakeHost.down, FakeHost.up, FakeHost.right, FakeHost.shiftDown,
                          FakeHost.shiftUp,
                          KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}"),
                          KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"),
                          KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}"),
                          KeyEvent(keyCode: VirtualKey.end, characters: "\u{F72B}"),
                          KeyEvent(keyCode: 0x2C, characters: "?", charactersIgnoringModifiers: "?", modifiers: .shift),
                          KeyEvent(keyCode: 0x14, characters: "#", charactersIgnoringModifiers: "#", modifiers: .shift),
                          KeyEvent(keyCode: 0x08, characters: "c", charactersIgnoringModifiers: "c", modifiers: .command),
                          KeyEvent(keyCode: 0x00, characters: "a", charactersIgnoringModifiers: "a", modifiers: .option)]
    }()

    static func context(_ g: inout SplitMix64, document: String) -> FieldContext {
        let length = (document as NSString).length
        var parts: FieldContext.Parts = g.oneIn(4) ? [] : .all
        if g.oneIn(4) { parts = FieldContext.Parts(rawValue: g.below(128)) }
        var range = g.oneIn(5) ? nil : FuzzValues.range(&g, length: length)
        // (A selected range starting near Int.min traps the token's start today: FuzzRegressionTests.)
        if !Fuzz.includeKnown, let r = range, r.lowerBound < Int.min / 2 { range = 0..<0 }
        let selection: Composer.Selection? = g.oneIn(3) ? nil
            : Composer.Selection(text: g.oneIn(4) ? "" : FuzzValues.foreignString(&g), range: g.oneIn(4) ? nil : g.oneIn(2) ? range : FuzzValues.range(&g, length: length))
        let before: FieldContext.BeforeCaret
        switch g.below(4) {
        case 0: before = .unknown
        case 1: before = .nothing
        default: before = .text(g.oneIn(3) ? FuzzValues.foreignString(&g) : String(document.suffix(1)))
        }
        let text = g.oneIn(4) ? nil : FieldText(before: FuzzValues.foreignString(&g), after: FuzzValues.foreignString(&g))
        var context = FieldContext(read: parts, field: g.oneIn(6) ? FieldInfo(app: "com.example.editor", secure: g.oneIn(3)) : nil,
                                   secure: g.oneIn(20), selectedRange: range, selection: selection, beforeCaret: before, text: text,
                                   passwordFieldUnknown: g.oneIn(5))
        context.selectionFollows = g.oneIn(8)
        return context
    }

    static func makeCase(_ g: inout SplitMix64) -> Case {
        let document = FuzzValues.foreignString(&g)
        var steps: [Step] = []
        for _ in 0..<(4 + g.below(16)) {
            switch g.below(10) {
            case 0..<6: steps.append(.key(g.pick(keys), context(&g, document: document)))
            case 6:
                let n = FuzzValues.integer(&g)
                // (A scroll of steps near Int.max traps the list's highlight today: FuzzRegressionTests F11.)
                let rows = Fuzz.includeKnown || n.magnitude < 1 << 40 ? n : 3
                steps.append(.event(g.pick([.pick(n), .scroll(rows), .delete(n), .handoff(n), .placeCaret(n)])))
            case 7:
                var id = FuzzValues.integer(&g)
                // (A field read's id of Int.min traps it today: FuzzRegressionTests.)
                if id == Int.min, !Fuzz.includeKnown { id = Int.min + 1 }
                steps.append(.event(g.oneIn(2) ? .field(context(&g, document: document), id: id, focus: g.oneIn(2) ? nil : FuzzValues.integer(&g))
                                    : .selection(g.oneIn(4) ? nil : Composer.Selection(text: FuzzValues.foreignString(&g),
                                                                                       range: FuzzValues.range(&g, length: (document as NSString).length)), id: id)))
            case 8:
                steps.append(.event(g.pick([.clipboard(.text(FuzzValues.foreignString(&g)), id: FuzzValues.integer(&g)), .commit, .cancel,
                                            .pointerDown, .blur, .passwordField(g.oneIn(3) ? nil : g.oneIn(2), focus: FuzzValues.integer(&g))])))
            default: steps.append(.settle)
            }
        }
        return Case(chinese: g.oneIn(2), document: document, steps: steps)
    }

    static func host(chinese: Bool, document: String) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.autocomplete = false
        let fixed = config
        let converter = Converter(client: BedrockClient(session: StubURLProtocol.session()), loadConfig: { fixed },
                                  loadCredentials: { _ in throw AWSConfigError.profileNotFound("none") },
                                  loadKey: { _, _ in nil }, loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        let host = FakeHost(services: services)
        host.document = document
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    static func run(_ c: Case) {
        let host = host(chinese: c.chinese, document: c.document)
        for step in c.steps {
            switch step {
            case let .key(key, context): host.press(key, with: context)
            case let .event(event): host.send(event)
            case .settle:
                host.settle(timeout: 0) { false }
                host.fireTimers()
            }
        }
        host.send(.blur)
        host.send(.close)
    }

    @Test func aSessionNeverTrapsOnWhatTheFieldSays() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "session fuzz") {
            Self.sessionChild()
        }
        Fuzz.report(result, name: "session", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            "\(Self.makeCase(&$0))"
        }
    }

    static func sessionChild() {
        Fuzz.run("session", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, _, _ in
            Self.run(Self.makeCase(&g))
        }
    }
}
