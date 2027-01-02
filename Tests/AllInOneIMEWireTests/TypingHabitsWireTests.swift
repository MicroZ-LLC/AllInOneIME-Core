import AllInOneIMECore
import AllInOneIMETestSupport
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class HabitsHost: WireHost, @unchecked Sendable {
    let learned = LearnedStore(file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    let typingConfig: Config
    let engine = FakeEngine()
    var notices: [String] = []
    var clicked = false
    var heldKeys: HeldKeyProbe {
        HeldKeyProbe(clicked: { [unowned self] in defer { clicked = false }; return clicked })
    }
    var words: [String] = []
    let queue = TestQueue()
    let clock = AllInOneIMEWire.ManualClock()

    init(_ config: Config) {
        typingConfig = config
        engine.dictionary = ["women": ["我们"], "yong": ["用"], "de": ["的"], "bedrock": ["Bedrock"]]
    }

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices(loadSettings: { [typingConfig] in typingConfig })
        services.learned = learned
        services.levelOne = { [engine] in .engine(engine) }
        services.englishDictionary = { EnglishDictionary([]) }
        services.learnEnglishWord = { [unowned self] in words.append($0) }
        services.uptime = { [clock] in clock.now }
        return services
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {
        if case let .notice(text) = output { notices.append(text) }
    }

    func panel(shown: Bool, in session: ComposerSession) {}

    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { _ = clock.after(seconds, work) }
}

private final class Desk {
    let host: HabitsHost
    private(set) var session: ComposerSession
    var document = ""
    var readable = true
    private var focus: UInt32 = 0
    private var t: UInt64 = 1000

    init(start: Language = .chinese, app: String = "win:notepad.exe", process: String = "notepad.exe") {
        var config = Config.default
        config.uiLanguage = "en"
        (config.inputLanguages, config.defaultInput) = ([.chinese, .english], start)
        host = HabitsHost(config)
        session = Self.session(host, app: app, process: process)
        refocus()
    }

    private static func session(_ host: HabitsHost, app: String, process: String) -> ComposerSession {
        ComposerSession(
            sid: 1, field: WireField(app: app, process: process, scopes: [0], layout: "00000409"), peer: .trustedClient,
            composer: Composer(), keepsComposer: false, host: host, allowsForeground: false, 
            enqueue: { [queue = host.queue] in queue.add($0) })
    }

    func openAnew() {
        _ = session.blur()
        session.close()
        session = Self.session(host, app: session.field.app, process: session.field.process)
        refocus()
    }

    func refocus() {
        _ = session.blur()
        focus += 1
        document = ""
        _ = session.focus(serial: focus, field: nil)
    }

    private var context: WireContext? {
        host.queue.drain()
        guard readable else { return nil }
        let caret = document.utf16.count
        return WireContext(sel: [caret, caret], before: String(document.suffix(32)))
    }

    private func put(_ outputs: [Output]) {
        for output in outputs {
            if case let .commit(text, _, _, _) = output { document += text }
        }
    }

    func type(_ text: String) {
        for character in text {
            t += 100
            let key = GoldenWriter.usKey(character)!
            let wire = WireKey(
                vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                modifiers: key.shift ? [.shift, .leftShift] : [])
            let result = session.keyDown(KeyFrame(sid: 1, t: t, key: wire, ctx: context))
            put(result.outputs)
            if !result.handled { document.append(character) }
        }
    }

    func pick(_ words: String...) { for word in words { type(word + " ") } }

    func shift() {
        for down in [true, false] {
            t += 50
            let key = WireKey(vk: 0x10, scan: 0x2A, text: "", textIgnoringModifiers: "", modifiers: down ? [.shift, .leftShift] : [])
            let frame = KeyFrame(sid: 1, t: t, key: key, ctx: context)
            put(down ? session.keyDown(frame).outputs : session.keyUp(frame).outputs)
        }
    }

    func said(_ text: String) -> Int {
        host.queue.drain()
        return host.notices.filter { $0.contains(text) }.count
    }
}

struct TypingHabitsWireTests {
    @Test func spacesBetweenChineseAndEnglishAreLearnedThenAdded() {
        let desk = Desk()
        desk.pick("women", "yong", "bedrock", "de")
        #expect(desk.document == "我们用Bedrock的")
        for _ in 1...3 {
            desk.refocus()
            desk.pick("women", "yong")
            desk.type(" ")
            desk.pick("bedrock")
            #expect(desk.document == "我们用 Bedrock")
        }
        #expect(desk.said("Now adding spaces") == 1)
        desk.refocus()
        desk.pick("women", "yong", "bedrock", "de")
        #expect(desk.document == "我们用 Bedrock 的")
    }

    @Test func noSpaceWhereTheTextCantBeReadOrInACodeEditor() {
        let desk = Desk()
        for _ in 0..<3 { desk.host.learned.mixedSpacing(.spacedByUser) }
        desk.readable = false
        desk.type("women ")
        desk.host.clicked = true
        desk.pick("bedrock")
        #expect(desk.document == "我们Bedrock")
        let editor = Desk(app: "win:code.exe", process: "code.exe")
        for _ in 0..<3 { editor.host.learned.mixedSpacing(.spacedByUser) }
        editor.pick("women", "bedrock")
        #expect(editor.document == "我们Bedrock")
    }

    @Test func anAppSwitchedTwiceStartsInThatInput() {
        let desk = Desk()
        for round in 1...2 {
            desk.openAnew()
            #expect(desk.session.composer.inputLanguage == .chinese)
            desk.shift()
            desk.type("hi")
            #expect(desk.said("from now on") == (round == 2 ? 1 : 0))
        }
        desk.openAnew()
        #expect(desk.session.composer.inputLanguage == .english)
    }

    @Test func aSwitchTheAppDoesByItselfIsHintedAtAndTheNextKeyEndsIt() {
        let desk = Desk(start: .english, app: "win:weixin.exe", process: "weixin.exe")
        #expect(desk.session.composer.inputLanguage == .chinese)
        desk.shift()
        desk.host.clock.advance(by: 1)
        #expect(desk.said("no need to press Shift first") == 1)
        desk.type("a")
        #expect(desk.session.input.notice == nil)
    }

    @Test func englishWordsTypedInEnglishAreToldAndOnesClickedIntoArent() {
        let desk = Desk(start: .english)
        desk.type("use terraform now terraform then ")
        #expect(desk.host.words.contains("terraform"))
        desk.refocus()
        desk.host.words = []
        desk.type("ter")
        desk.document = "other"
        desk.type("raform now ")
        #expect(!desk.host.words.contains("raform") && !desk.host.words.contains("terraform"))
    }

    @Test func aPasswordFieldTeachesNothing() {
        let desk = Desk(start: .english)
        _ = desk.session.focus(serial: 90, field: WireField(app: "win:notepad.exe", process: "notepad.exe", secure: true, scopes: [31], layout: "00000409"))
        desk.type("terraform now ")
        #expect(desk.host.words.isEmpty)
    }

    private static let hidden = WireField(
        app: "win:notepad.exe", process: "notepad.exe", scopes: [WireField.privateScope], layout: "00000409")

    @Test(arguments: [hidden, WireField(app: "win:1password.exe", process: "1password.exe", scopes: [0], layout: "00000409")])
    func aPrivateFieldTellsNoWordTypedSwitchedOrLeft(_ field: WireField) {
        for ends in [{ (desk: Desk) in desk.type("now ") }, { $0.shift() }, { $0.refocus() }] {
            let (open, desk) = (Desk(start: .english), Desk(start: .english))
            _ = desk.session.focus(serial: 1, field: field)
            for desk in [open, desk] {
                desk.type("use terraform for terraform ")
                ends(desk)
            }
            #expect(open.host.words.contains("terraform") && desk.host.words.isEmpty, "\(desk.host.words)")
        }
    }

    @Test func aPrivateFieldTeachesNoSpacing() {
        for (field, learns) in [(WireField?.none, true), (Self.hidden, false)] {
            let desk = Desk()
            for round in 1...4 {
                desk.refocus()
                if let field { _ = desk.session.focus(serial: UInt32(round + 1), field: field) }
                desk.pick("women", "yong")
                desk.type(" ")
                desk.pick("bedrock")
            }
            #expect((desk.said("Now adding spaces") == 1) == learns)
            #expect((desk.host.learned.spacesMixedText == true) == learns)
        }
    }

    @Test func aPrivateFieldTeachesNoStartingInput() {
        for (field, learns) in [(WireField?.none, true), (Self.hidden, false)] {
            let desk = Desk()
            for round in 1...4 {
                desk.openAnew()
                if let field { _ = desk.session.focus(serial: UInt32(round + 1), field: field) }
                if desk.session.composer.inputLanguage == .chinese { desk.shift() }
                desk.type("now ")
            }
            #expect((desk.host.learned.startingInput(in: "win:notepad.exe") != nil) == learns)
        }
    }
}
