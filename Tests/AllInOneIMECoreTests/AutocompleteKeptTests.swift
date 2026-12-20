import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteKeptTests {
    static let iss = Autocomplete.Context(before: "iss", after: "\nFrobnicate")

    @Test(.bug(id: "AC-7", "the kept suggestions ignore the text after the caret and the app"))
    func aSuggestionIsKeptForTheTextAfterTheCaretAndTheApp() {
        var cache = Autocomplete.Cache()
        cache.add(Autocomplete.Cache.Entry("ue", for: Self.iss, in: "com.apple.TextEdit"))
        #expect(cache.kept(for: Self.iss, in: "com.apple.textedit")?.rest == "ue")
        #expect(cache.kept(for: Autocomplete.Context(before: "issu", after: "\nFrobnicate"), in: "com.apple.TextEdit")?.rest == "e")
        #expect(cache.kept(for: Autocomplete.Context(before: "iss"), in: "com.apple.TextEdit") == nil)
        #expect(cache.kept(for: Self.iss, in: "com.apple.Notes") == nil)
        #expect(cache.kept(for: Self.iss, in: nil) == nil)
        cache.add(Autocomplete.Cache.Entry("ue to fix", for: Self.iss, in: "com.apple.Notes"))
        #expect(cache.entries.count == 2 && cache.kept(for: Self.iss, in: "com.apple.TextEdit")?.rest == "ue")
    }

    @Test(.bug(id: "AC-10", "Esc takes a suggestion down, and it comes back for the same text"))
    func oneWavedAwayGoesAndIsNotShownAgainForItsText() {
        var cache = Autocomplete.Cache()
        let hello = Autocomplete.Context(before: "Hello")
        let entry = Autocomplete.Cache.Entry(" world, how are you?", for: hello, in: "com.example.editor")
        cache.add(entry)
        cache.reject(entry)
        #expect(cache.entries.isEmpty && cache.kept(for: hello, in: "com.example.editor") == nil)
        #expect(cache.isRejected(" world, how are you?", for: hello, in: "com.example.editor"))
        #expect(cache.isRejected("world, how are you", for: hello, in: "com.example.editor"))
        #expect(cache.isRejected("ld, how are you?", for: Autocomplete.Context(before: "Hello wor"), in: "com.example.editor"))
        #expect(!cache.isRejected(" there, how are you?", for: hello, in: "com.example.editor"))
        #expect(!cache.isRejected(" world, how are you?", for: Autocomplete.Context(before: "Oh, Hello"), in: "com.example.editor"))
        #expect(!cache.isRejected(" world, how are you?", for: hello, in: "com.apple.Notes"))
        cache.add(Autocomplete.Cache.Entry(" there!", for: hello, in: "com.example.editor"))
        #expect(cache.kept(for: hello, in: "com.example.editor")?.rest == " there!")
        for n in 0..<25 { cache.reject(Autocomplete.Cache.Entry(" \(n).", for: Autocomplete.Context(before: "Item \(n)"), in: nil)) }
        #expect(cache.rejected.count == Autocomplete.Cache.capacity)
    }

    func field(_ answer: @escaping @Sendable (String) -> String, app: String = "com.example.editor",
               store: AutocompleteStore = AutocompleteStore()) -> (host: FakeHost, model: ContinuingModel, clock: Uptime) {
        var config = Config.default
        config.provider = .apple
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.autocomplete = true
        let fixed = config
        let model = ContinuingModel(answer: answer)
        let clock = Uptime()
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, appleModel: model), loadSettings: { fixed })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.autocomplete = store
        let host = FakeHost(services: services)
        host.app = app
        host.appTypesKeys = true
        host.focus()
        return (host, model, clock)
    }

    func pauseEnds(_ host: FakeHost, _ clock: Uptime) {
        clock.advance(1)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        host.settle(timeout: 5) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
    }

    @Test(.bug(id: "AC-10", "Esc takes a suggestion down, and it comes back for the same text"))
    func escMeansNotThisOne() async {
        await withInterfaceLanguage("en") {
            let (host, model, clock) = field { prompt in
                let before = prompt.components(separatedBy: "</before>")[0].replacingOccurrences(of: "<before>", with: "")
                let sentence = "See you tomorrow at noon."
                if before.hasPrefix("See you") { return String(sentence.dropFirst(before.count)) }
                return " and more."
            }
            host.type("See you")
            pauseEnds(host, clock)
            #expect(host.ghost == " tomorrow at noon.")
            host.type(" to")
            #expect(host.ghost == "morrow at noon.")
            #expect(host.press(FakeHost.escape) && host.ghost == nil)
            host.type("m")
            pauseEnds(host, clock)
            #expect(model.requests.count == 2 && host.ghost == nil)
            host.document = "See yo"
            host.type("u")
            pauseEnds(host, clock)
            #expect(model.requests.count == 3 && host.ghost == nil)
            host.document = "Thanks, se"
            host.type("e")
            pauseEnds(host, clock)
            #expect(host.ghost == " and more.")
        }
    }

    @Test(.bug(id: "AC-10", "Esc takes a suggestion down, and it comes back for the same text"))
    func notThisOneInThisApp() async {
        await withInterfaceLanguage("en") {
            let store = AutocompleteStore()
            let editor = field({ _ in "ld, how are you?" }, store: store)
            editor.host.type("Hello wor")
            pauseEnds(editor.host, editor.clock)
            #expect(editor.host.press(FakeHost.escape))
            let notes = field({ _ in "ld, how are you?" }, app: "com.apple.Notes", store: store)
            notes.host.type("Hello wor")
            pauseEnds(notes.host, notes.clock)
            #expect(notes.host.ghost == "ld, how are you?")
        }
    }

    @Test(.bug(id: "AC-10", "Esc takes a suggestion down, and it comes back for the same text"))
    func notThisOneInTheAppAfreshOrInAnotherField() async {
        await withInterfaceLanguage("en") {
            let store = AutocompleteStore()
            let editor = field({ _ in "ld, how are you?" }, store: store)
            editor.host.type("Hello wor")
            pauseEnds(editor.host, editor.clock)
            #expect(editor.host.ghost == "ld, how are you?")
            #expect(editor.host.press(FakeHost.escape) && editor.host.ghost == nil)
            editor.host.send(.blur)
            editor.host.focus()
            editor.host.document = "Hello wo"
            editor.host.type("r")
            pauseEnds(editor.host, editor.clock)
            #expect(editor.model.requests.count == 2 && editor.host.ghost == nil, "afresh: asked, said again, not shown")
            let other = field({ _ in "ld, how are you?" }, store: store)
            other.host.type("Hello wor")
            pauseEnds(other.host, other.clock)
            #expect(other.model.requests.count == 1 && other.host.ghost == nil, "another field of the app: not shown")
        }
    }
}
