import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct InlineAnswerSessionTests {
    static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    static let escape = KeyEvent(keyCode: VirtualKey.escape, characters: "\u{1B}")
    static let undo = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)

    struct Rig {
        var host: FakeHost
        var model: CloudModel
        var clock: Uptime
        var store: AutocompleteStore

        func start(_ document: String = "") {
            host.document = document
            host.focus()
        }

        func pauseEnds() {
            clock.advance(1)
            host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            host.settle(timeout: 5) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
        }

        func take() {
            clock.advance(0.2)
            if host.press(InlineAnswerSessionTests.tab) == false { Issue.record("Tab went to the app") }
        }
    }

    func rig(wantedOnly: Bool = false, suggests: String = " and more.", pinyin: [String: [String]] = [:], change: (inout Config) -> Void = { _ in },
             services adjust: (inout SessionServices) -> Void = { _ in }) -> Rig {
        var config = Config.default
        config.provider = .apple
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.autocompleteOnHere()
        change(&config)
        let fixed = config, model = CloudModel { _ in suggests }, clock = Uptime(), store = AutocompleteStore()
        var services = SessionServices(converter: model.converter { fixed }, loadSettings: { fixed })
        let engine = FakeEngine()
        engine.dictionary.merge(pinyin) { $1 }
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.buttonUsedWithin = { _ in false }
        services.pointerUsedWithin = { _ in false }
        services.autocomplete = store
        services.inlineAnswerPlace = { InlineAnswer.Place(timeZone: TimeZone(identifier: "Asia/Shanghai")!, region: "CN") }
        adjust(&services)
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        host.readsWhatIsWanted = wantedOnly
        host.waitsForTheCloud()
        return Rig(host: host, model: model, clock: clock, store: store)
    }

    @Test func aSumIsLeftToASystemThatAnswersItInTheField() async {
        await withInterfaceLanguage("en") {
            let r = rig(services: { $0.systemAnswersSums = { $0 == "com.apple.TextEdit" } })
            r.host.app = "com.apple.TextEdit"
            r.start("The bill was ")
            r.host.type("14+5=")
            r.pauseEnds()
            #expect(r.host.ghost == nil && r.model.requests.isEmpty)
            #expect(r.host.press(Self.tab) == false, "Tab is the app's")
            let other = rig(services: { $0.systemAnswersSums = { $0 == "com.apple.TextEdit" } })
            other.host.app = "com.tinyspeck.slackmacgap"
            other.start("The bill was ")
            other.host.type("14+5=")
            #expect(other.host.ghost == "19")
        }
    }

    @Test(arguments: [false, true]) func anAnswerIsUpOnTheKeyAndTabPutsItIn(wantedOnly: Bool) async {
        await withInterfaceLanguage("en") {
            let r = rig(wantedOnly: wantedOnly)
            r.start("1")
            r.host.type("2+5=")
            #expect(r.host.ghost == "17", "the field's own text counts, not only what was typed")
            r.pauseEnds()
            #expect(r.model.requests.isEmpty && r.host.fieldReads == 0)
            r.take()
            #expect(r.host.document == "12+5=17" && r.host.ghost == nil)
            #expect(r.store.metrics == Autocomplete.Metrics())
        }
    }

    @Test func aTabTooSoonIsTheApps() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            r.start()
            r.host.type("3+5=")
            #expect(!r.host.press(Self.tab) && r.host.ghost == nil && r.host.document == "3+5=")
        }
    }

    @Test func anyOtherKeyTakesItDown() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            r.start()
            r.host.type("5 miles")
            #expect(r.host.ghost == " (8 km)")
            r.host.type(",")
            #expect(r.host.ghost == nil && r.host.document == "5 miles,")
            r.pauseEnds()
            #expect(r.model.requests.count == 1, "with no answer, Autocomplete works as before")
        }
    }

    @Test func escapeMeansNotThisOne() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            r.start()
            r.host.type("3+5=")
            #expect(r.host.press(Self.escape) && r.host.ghost == nil)
            r.host.press(KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}"))
            r.host.document.removeLast()
            r.host.type("=")
            #expect(r.host.ghost == nil)
        }
    }

    @Test func aKindNotTakenTenTimesStopsInThatApp() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            r.start()
            for count in 1...10 {
                r.host.type("3+5=")
                #expect(r.host.ghost == "8", "\(count)")
                r.host.type("; ")
            }
            r.host.type("3+5=")
            #expect(r.host.ghost == nil)
            r.host.type(" 5 miles")
            #expect(r.host.ghost == " (8 km)", "the other kinds go on")
            r.store.switched(on: false)
            r.store.switched(on: true)
            r.host.type("; 3+5=")
            #expect(r.host.ghost == "8")
        }
    }

    @Test func oneTakenStartsTheCountOverAndUndoTakesItBack() async {
        await withInterfaceLanguage("en") {
            let r = rig(), app = "com.example.editor"
            r.start()
            for _ in 1...3 { r.host.type("3+5=; ") }
            #expect(r.store.learning.answersNotTaken(.sum, in: app) == 3)
            r.host.type("3+5=")
            r.take()
            #expect(r.store.learning.answersNotTaken(.sum, in: app) == 0)
            #expect(!r.host.press(Self.undo))
            #expect(r.store.learning.answersNotTaken(.sum, in: app) == 4 && r.store.metrics.undone == 0)
        }
    }

    @Test func aWordStillBeingTypedIsNotAnAnswerIgnored() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            r.start()
            r.host.type("5 mile")
            #expect(r.host.ghost == " (8 km)")
            r.host.type("s")
            #expect(r.host.ghost == " (8 km)" && r.store.learning.answersNotTaken(.unit, in: "com.example.editor") == 0)
        }
    }

    @Test func offWhereAutocompleteIs() async {
        await withInterfaceLanguage("en") {
            let off = rig { $0.autocomplete = false }
            off.start()
            off.host.type("3+5=")
            #expect(off.host.ghost == nil)
            for app in ["com.apple.dt.Xcode", "com.1password.1password"] {
                let r = rig()
                r.host.app = app
                r.start()
                r.host.type("3+5=")
                #expect(r.host.ghost == nil, "\(app)")
            }
            let terminal = rig()
            terminal.host.terminal = true
            terminal.start()
            terminal.host.type("3+5=")
            #expect(terminal.host.ghost == nil)
        }
    }

    @Test func noYesToTheCloudNeeded() async {
        await withInterfaceLanguage("en") {
            let r = rig { $0.cloudAutocompleteMac = nil }
            r.start()
            #expect(!r.host.session.autocompleteMayRun())
            r.host.type("3+5=")
            #expect(r.host.ghost == "8")
            r.host.send(.configChanged)
            #expect(r.host.ghost == "8")
        }
    }

    @Test(arguments: [false, true]) func aPinyinCommitIsAnswered(wantedOnly: Bool) async {
        await withInterfaceLanguage("en") {
            let r = rig(wantedOnly: wantedOnly, pinyin: ["xiazhousan": ["下周三"], "tianhou": ["天后"]]) { $0.setOrder([Language.chinese]) }
            r.start("我们")
            r.host.type("xiazhousan")
            #expect(r.host.ghost == nil)
            r.host.type(" ")
            #expect(r.host.document == "我们下周三" && r.host.session.autocomplete.suggestion?.answer == .date)
            #expect(r.host.ghost?.hasPrefix("（") == true && r.model.requests.isEmpty)
            r.host.type("n")
            #expect(r.host.ghost == nil, "composing takes it down")
            #expect(r.store.learning.answersNotTaken(.date, in: "com.example.editor") == 1)
        }
    }

    @Test func aFieldThatTellsNoTextGoesByWhatWasTyped() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            r.host.tellsNoText = true
            r.host.appTypesKeys = true
            r.start()
            func press(_ text: String) { r.host.press(KeyEvent(keyCode: 0, characters: text), with: FieldContext(read: [.secure])) }
            for key in ["3", "+", "5", "="] { press(key) }
            #expect(r.host.ghost == "8" && r.model.requests.isEmpty)
        }
    }

    @Test func aFieldThatTellsNoTextButHoldsSomeGetsNoAnswerUntilANewLine() async {
        await withInterfaceLanguage("en") {
            let r = rig()
            (r.host.tellsNoText, r.host.appTypesKeys) = (true, true)
            r.start("100+")
            func press(_ event: KeyEvent) { r.host.press(event, with: FieldContext(read: [.secure])) }
            for key in ["2", "*", "3", "="] { press(KeyEvent(keyCode: 0, characters: key)) }
            #expect(r.host.ghost == nil)
            press(FakeHost.enter)
            for key in ["2", "*", "3", "="] { press(KeyEvent(keyCode: 0, characters: key)) }
            #expect(r.host.ghost == "6")
        }
    }

    @Test func whatWasLearnedBeforeIsStillRead() throws {
        let old = Data(#"{"apps":{"a":{"outcomes":[true],"stopped":false,"dismissedInARow":0}}}"#.utf8)
        var learning = try JSONDecoder().decode(Autocomplete.Learning.self, from: old)
        #expect(learning.apps["a"]?.outcomes == [true] && !learning.answersStopped(.sum, in: "a"))
        learning.setAnswersNotTaken(10, .sum, in: "A")
        let kept = try JSONDecoder().decode(Autocomplete.Learning.self, from: JSONEncoder().encode(learning))
        #expect(kept.answersStopped(.sum, in: "a") && !kept.answersStopped(.unit, in: "a"))
    }
}
