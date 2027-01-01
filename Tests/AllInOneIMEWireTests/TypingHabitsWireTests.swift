import AllInOneIMECore
import AllInOneIMETestSupport
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class HabitsHost: WireHost, @unchecked Sendable {
    var learned: LearnedStore?
    var learnedHabits: LearnedStore? { learned }
    var typingConfig: Config
    var learns = true
    var notices: [String] = []
    var words: [String] = []
    var ended = 0
    let clock = AllInOneIMEWire.ManualClock()

    init(_ config: Config) {
        typingConfig = config
        learned = LearnedStore(file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    }

    func perform(_ effect: Composer.Effect, in session: ComposerSession) {
        if case let .notice(text) = effect { notices.append(text) }
    }

    func panel(shown: Bool, in session: ComposerSession) {}

    func sessionFocused(_ session: ComposerSession) {
        let start = typingConfig.startingInput(
            in: session.field.app, among: session.composer.inputLanguages, code: false, learned: learned?.startingInput(in: session.field.app))
        session.composer.setInput(start)
    }

    func learningField(in session: ComposerSession) -> FieldInfo? {
        learns ? FieldInfo(app: session.field.app, terminal: false, secure: session.field.keepsNothing) : nil
    }

    func typedInEnglish(_ words: [String], in session: ComposerSession) { self.words += words }

    func endNotice(in session: ComposerSession) { ended += 1 }

    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { _ = clock.after(seconds, work) }
}

private final class Desk {
    let host: HabitsHost
    let session: ComposerSession
    var document = ""
    var readable = true
    private var focus: UInt32 = 0
    private var t: UInt64 = 1000

    init(start: Language = .chinese, app: String = "win:notepad.exe", process: String = "notepad.exe") {
        var config = Config.default
        config.uiLanguage = "en"
        (config.inputLanguages, config.defaultInput) = ([.chinese, .english], start)
        host = HabitsHost(config)
        let engine = FakeEngine()
        engine.dictionary = ["women": ["我们"], "yong": ["用"], "de": ["的"], "bedrock": ["Bedrock"]]
        let composer = Composer(engine: EnglishWordsEngine(base: engine, dictionary: EnglishDictionary([])))
        composer.inputLanguages = [.chinese, .english]
        composer.messages = .make(language: "en", terms: .windows)
        session = ComposerSession(
            sid: 1, field: WireField(app: app, process: process, scopes: [0], layout: "00000409"), peer: .trustedClient, composer: composer,
            host: host, allowsForeground: false, enqueue: { $0() })
        refocus()
    }

    func refocus() {
        _ = session.blur()
        focus += 1
        document = ""
        _ = session.focus(serial: focus, field: nil)
    }

    private var context: WireContext? {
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

    func said(_ text: String) -> Int { host.notices.filter { $0.contains(text) }.count }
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

    @Test func noSpaceWhereTheTextCantBeReadOrNothingIsLearned() {
        let desk = Desk()
        for _ in 0..<3 { desk.host.learned?.mixedSpacing(.spacedByUser) }
        desk.readable = false
        desk.pick("women", "bedrock")
        #expect(desk.document == "我们Bedrock")
        desk.readable = true
        desk.host.learns = false
        desk.refocus()
        desk.pick("women", "bedrock")
        #expect(desk.document == "我们Bedrock")
        let editor = Desk(app: "win:code.exe", process: "code.exe")
        for _ in 0..<3 { editor.host.learned?.mixedSpacing(.spacedByUser) }
        editor.pick("women", "bedrock")
        #expect(editor.document == "我们Bedrock")
    }

    @Test func anAppSwitchedTwiceStartsInThatInput() {
        let desk = Desk()
        for round in 1...2 {
            desk.refocus()
            #expect(desk.session.composer.inputLanguage == .chinese)
            desk.shift()
            desk.type("hi")
            #expect(desk.said("from now on") == (round == 2 ? 1 : 0))
        }
        desk.refocus()
        #expect(desk.session.composer.inputLanguage == .english)
    }

    @Test func aSwitchTheAppDoesByItselfIsHintedAtAndTheNextKeyEndsIt() {
        let desk = Desk(start: .english, app: "win:weixin.exe", process: "weixin.exe")
        #expect(desk.session.composer.inputLanguage == .chinese)
        desk.shift()
        desk.host.clock.advance(by: 1)
        #expect(desk.said("no need to press Shift first") == 1)
        desk.type("a")
        #expect(desk.host.ended == 1)
    }

    @Test func englishWordsTypedInEnglishAreToldAndOnesClickedIntoArent() {
        let desk = Desk(start: .english)
        desk.type("use terraform now ")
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
                desk.type("use terraform ")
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
            #expect((desk.host.learned?.spacesMixedText == true) == learns)
        }
    }

    @Test func aPrivateFieldTeachesNoStartingInput() {
        for (field, learns) in [(WireField?.none, true), (Self.hidden, false)] {
            let desk = Desk()
            desk.host.learns = false
            for round in 1...4 {
                desk.refocus()
                if let field { _ = desk.session.focus(serial: UInt32(round + 1), field: field) }
                if desk.session.composer.inputLanguage == .chinese { desk.shift() }
                desk.type("now ")
            }
            #expect((desk.host.learned?.startingInput(in: "win:notepad.exe") != nil) == learns)
        }
    }
}
