import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class DiagnosisModel: AppleModelBackend, @unchecked Sendable {
    let availability = AppleModelAvailability.available
    let contextSize = 8192
    let supportedLanguages: Set<String> = ["en", "zh", "ja", "fr", "de", "es"]
    private let lock = NSLock()
    private var _requests: [AppleModelRequest] = []
    let answer: @Sendable (String) -> String

    init(_ answer: @escaping @Sendable (String) -> String) { self.answer = answer }

    var requests: [AppleModelRequest] { lock.withLock { _requests } }
    var prompts: [String] { requests.map(\.prompt) }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        lock.withLock { _requests.append(request) }
        let text = answer(request.prompt)
        return AsyncThrowingStream { continuation in
            continuation.yield(AppleModelSnapshot(text: text))
            continuation.finish()
        }
    }
}

final class DiagnosisClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 5000
    var now: TimeInterval { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

struct TrimCase: Sendable, CustomTestStringConvertible {
    let raw: String
    let before: String
    let shown: String?
    let note: String

    init(_ raw: String, after before: String, shows shown: String?, _ note: String) {
        (self.raw, self.before, self.shown, self.note) = (raw, before, shown, note)
    }

    var testDescription: String { "\(note): \(before.debugDescription) + \(raw.debugDescription)" }
}

@Suite(.serialized)
struct AutocompleteDiagnosisTests {
    static func ownersConfig() -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.modelId = "us.anthropic.claude-haiku-5-5"
        config.autocomplete = true
        config.englishWords = ["frobnicate"]
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, .chinese])
        return config
    }

    final class Settings: @unchecked Sendable {
        var config: Config
        init(_ config: Config = AutocompleteDiagnosisTests.ownersConfig()) { self.config = config }
    }

    struct Field {
        let host: FakeHost
        let model: DiagnosisModel
        let clock: DiagnosisClock
        let store: AutocompleteStore
        let cloudAsked: Locked<Int>

        var pauses: [TimerID] { host.timers.filter { if case .autocomplete = $0 { true } else { false } } }

        func pauseEnds() {
            clock.advance(0.2)
            host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            host.settle(timeout: 10) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
        }

        func place(_ document: String, caret: Int) {
            host.document = document
            host.selection = caret..<caret
        }
    }

    func field(_ settings: Settings = Settings(), app: String = "com.apple.TextEdit", store: AutocompleteStore = AutocompleteStore(),
               model: DiagnosisModel) -> Field {
        let clock = DiagnosisClock()
        let cloudAsked = Locked(initialState: 0)
        let converter = Converter(loadConfig: { settings.config },
                                  loadCredentials: { _ in cloudAsked.withLock { $0 += 1 }; throw ProviderError.missingKey(.bedrock) },
                                  loadKey: { _, _ in cloudAsked.withLock { $0 += 1 }; return nil },
                                  loadJargon: { _ in [] }, appleModel: model)
        var services = SessionServices(converter: converter, loadSettings: { settings.config })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.autocomplete = store
        services.appName = { ["com.apple.TextEdit": "TextEdit", "com.apple.Notes": "Notes", "com.example.editor": "Editor"][$0] }
        let host = FakeHost(services: services)
        host.app = app
        host.appTypesKeys = true
        host.focus()
        return Field(host: host, model: model, clock: clock, store: store, cloudAsked: cloudAsked)
    }

    @Test(.bug(id: "AC-1", "a suggestion that copies the text after the caret is shown"))
    func theOwnersFrobnicateIsTheTextAfterTheCaretCopied() async {
        await withInterfaceLanguage("en") {
            let model = DiagnosisModel { prompt in
                prompt == "<before>iss</before>\n<after>\nFrobnicate</after>" ? "Frobnicate" : "<after>iss</after>"
            }
            let f = field(model: model)
            f.host.type("iss")
            f.place("iss\nFrobnicate", caret: 3)
            f.pauseEnds()
            #expect(Autocomplete.route(Self.ownersConfig()) == .onDevice && f.cloudAsked.withLock { $0 } == 0)
            #expect(model.prompts == ["<before>iss</before>\n<after>\nFrobnicate</after>"])
            #expect(f.host.ghost == nil, "AC-1: shown \(f.host.ghost.map { "“\($0)”" } ?? "nothing"), the word already after the caret")
            f.clock.advance(0.5)
            f.host.press(FakeHost.tab)
            #expect(!f.host.document.hasPrefix("issFrobnicate"), "AC-1: Tab made the field \(f.host.document.debugDescription)")
        }
    }

    @Test(.bug(id: "AC-1", "a suggestion that copies a word of the field after a partial word is shown"))
    func aWordOfTheFieldCopiedAfterAPartialWordIsNotShown() async {
        await withInterfaceLanguage("en") {
            let model = DiagnosisModel { _ in "<after>frobnicate</after>" }
            let f = field(model: model)
            f.host.document = "Testing English words: frobnicate\n"
            f.host.type("iss")
            f.pauseEnds()
            #expect(model.prompts == ["<before>Testing English words: frobnicate\niss</before>"])
            #expect(f.host.ghost == nil, "AC-1: shown \(f.host.ghost.map { "“\($0)”" } ?? "nothing") right after “iss”")
        }
    }

    @Test(.bug(id: "AC-7", "the kept suggestions ignore the text after the caret and the app"))
    func aSuggestionKeptForOneFieldIsNotShownInAnotherThatDiffersAfterTheCaret() async {
        await withInterfaceLanguage("en") {
            let model = DiagnosisModel { prompt in
                prompt == "<before>iss</before>\n<after>\nFrobnicate</after>" ? "Frobnicate" : "<after>ue</after>"
            }
            let store = AutocompleteStore()
            let editor = field(store: store, model: model)
            editor.host.type("iss")
            editor.place("iss\nFrobnicate", caret: 3)
            editor.pauseEnds()
            editor.host.press(FakeHost.escape)
            let notes = field(app: "com.apple.Notes", store: store, model: model)
            notes.host.type("iss")
            notes.pauseEnds()
            #expect(model.prompts.count == 2, "AC-7: the note's “iss” wasn't asked about: \(model.prompts)")
            #expect(notes.host.ghost != "Frobnicate", "AC-7: TextEdit's suggestion, made for the text after its caret, is up in Notes")
        }
    }

    static let issAnswers: [TrimCase] = [
        TrimCase("", after: "iss", shows: nil, "control, nothing"),
        TrimCase("<after></after>", after: "iss", shows: nil, "control, empty tags"),
        TrimCase("<after>ue</after>", after: "iss", shows: "ue", "control, the word finished"),
        TrimCase("ue to reschedule.", after: "iss", shows: "ue to reschedule.", "control, real with few-shot examples"),
        TrimCase("<after>iss</after>", after: "iss", shows: nil, "AC-2, real (5 of 5): the partial word again"),
        TrimCase("iss", after: "iss", shows: nil, "AC-2, the partial word again, no tags"),
        TrimCase("<after>issue</after>", after: "iss", shows: "ue", "AC-2, the whole word, its start again"),
        TrimCase("Frobnicate", after: "iss", shows: nil, "AC-5, real (with Frobnicate after the caret): a new word glued on"),
    ]

    @Test(.bug(id: "AC-2"), .bug(id: "AC-5"), arguments: issAnswers)
    func whatIsShownAfterTheOwnersIss(_ answer: TrimCase) async {
        await withInterfaceLanguage("en") {
            let f = field(model: DiagnosisModel { _ in answer.raw })
            f.host.type("iss")
            f.pauseEnds()
            #expect(f.model.prompts == ["<before>iss</before>"] && f.cloudAsked.withLock { $0 } == 0)
            #expect(f.host.ghost == answer.shown, "\(answer.note): shown \(f.host.ghost.map { "“\($0)”" } ?? "nothing")")
        }
    }

    static let echoes: [TrimCase] = [
        TrimCase("<after>iss</after>", after: "iss", shows: nil, "real"),
        TrimCase("<after>iss", after: "Frobnicate\niss", shows: nil, "real"),
        TrimCase("<after>iss</after>", after: "Frobnicate. iss", shows: nil, "real"),
        TrimCase("<after>the rep</after>", after: "I will send you the rep", shows: nil, "real"),
        TrimCase("iss.", after: "Testing English words: frobnicate\niss", shows: nil, "real with few-shot examples"),
        TrimCase("<after>issue</after>", after: "iss", shows: "ue", "the whole word"),
        TrimCase("<after>about the iss</after>", after: "Hello, I wanted to ask about the iss", shows: nil, "control, real (8+ characters)"),
        TrimCase("Please find attached the", after: "Please find attached the", shows: nil, "control, real"),
        TrimCase("<after>that's right.</after>", after: "I think that", shows: " that's right.", "control: only starts like the text's end"),
    ]

    @Test(.bug(id: "AC-2", "the end of the text said again in under 8 characters is shown"), arguments: echoes)
    func anAnswerThatSaysTheTextsEndAgainIsNotShown(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }

    static let shortWords: [TrimCase] = [
        TrimCase("<after>there</after>", after: "Hi", shows: " there", "real"),
        TrimCase("<after>another time?</after>", after: "Can we move the meeting to", shows: " another time?", "real"),
        TrimCase("<after>the meeting</after>", after: "Looking forward to", shows: " the meeting", "real"),
        TrimCase("<after>need more details</after>", after: "Let me know if you have any questions or", shows: " need more details", "real"),
        TrimCase("<after>go ahead</after>", after: "I think we should", shows: " go ahead", "control, real"),
        TrimCase("<after>ld</after>", after: "Hello wor", shows: "ld", "control, real"),
        TrimCase("<after>is</after>", after: "Th", shows: "is", "control, real"),
        TrimCase("<after>sure</after>", after: "ok", shows: " sure", "control, real (ok is in the tech list)"),
    ]

    @Test(.bug(id: "AC-3", "no space after a word of one or two letters"), arguments: shortWords)
    func aNewWordAfterAShortWordGetsItsSpace(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }

    static let punctuation: [TrimCase] = [
        TrimCase("<after>meeting</after>", after: "Could you please send me the slides from yesterday's", shows: " meeting", "real"),
        TrimCase("<after>what's up</after>", after: "Hi John,", shows: " what's up", "real answer (asked after “Hi John, ”)"),
        TrimCase("<after>I will review it today.</after>", after: "Thanks for the update.", shows: " I will review it today.", "after a full stop"),
        TrimCase("<after>on the second floor</after>", after: "The meeting is at 3pm in room 4", shows: " on the second floor", "after a digit"),
        TrimCase("<after>5 of the app</after>", after: "We shipped version 3.", shows: "5 of the app", "control: a decimal"),
        TrimCase("<after>明天见</after>", after: "好的，", shows: "明天见", "control: Chinese"),
        TrimCase("<after>meeting?</after>", after: "Could you please send me the slides from yesterday's ", shows: "meeting?", "control, real: after a space"),
    ]

    @Test(.bug(id: "AC-4", "no space after punctuation, a digit or an apostrophe"), arguments: punctuation)
    func aNewWordAfterPunctuationGetsItsSpace(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }

    static let gluedWords: [TrimCase] = [
        TrimCase("<after>later</after>", after: "See you tomo", shows: nil, "real: “tomolater”"),
        TrimCase("<after>it means to fiddle with something</after>", after: "I learned the word frobnicate today. iss", shows: nil, "real"),
        TrimCase("Frobnicate", after: "iss", shows: nil, "real: a capital right after small letters"),
        TrimCase("<after>meeting</after>", after: "Thanks for the mee", shows: "ting", "a whole word for a partial one: its rest"),
        TrimCase("<after>ld</after>", after: "Hello wor", shows: "ld", "control, real"),
        TrimCase("<after>rrow!</after>", after: "See you tomo", shows: "rrow!", "control"),
    ]

    @Test(.bug(id: "AC-5", "an unfinished word gets an unrelated word glued on"), arguments: gluedWords)
    func anUnfinishedWordIsFinishedOrNothingIsShown(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }

    static let abbreviations: [TrimCase] = [
        TrimCase(" Mr. Smith about the delay.", after: "Please tell", shows: " Mr. Smith about the delay.", "a title"),
        TrimCase(", e.g. grep or ripgrep.", after: "Use a search tool", shows: ", e.g. grep or ripgrep.", "e.g."),
        TrimCase(" version 3.5 of the app", after: "We shipped", shows: " version 3.5 of the app", "control: a decimal"),
    ]

    @Test(.bug(id: "AC-11", "a suggestion is cut after an abbreviation's full stop"), arguments: abbreviations)
    func anAbbreviationDoesNotEndTheSuggestion(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }

    @Test(.bug(id: "AC-8", "“it stopped there” is said in an app set to Always, where it doesn't stop"))
    func anAppSetToAlwaysIsNotSaidToHaveStopped() async {
        await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.appProfiles = ["com.example.editor": AppProfile(autocomplete: true)]
            let store = AutocompleteStore()
            store.learn { learning in for _ in 0..<29 { _ = learning.record(false, in: "com.example.editor") } }
            let f = field(settings, app: "com.example.editor", store: store, model: DiagnosisModel { _ in "<after>ld, how are you?</after>" })
            f.host.type("Hello wor")
            f.pauseEnds()
            #expect(f.host.ghost == "ld, how are you?")
            #expect(f.host.press(FakeHost.escape))
            let said = f.host.outputs.compactMap { if case let .notice(text) = $0 { text } else { nil } }
            #expect(!said.contains { $0.contains("stopped") }, "AC-8: said \(said)")
            #expect(store.metrics.stoppedApps == 0, "AC-8: counted as stopped")
            f.host.type("l")
            #expect(!f.pauses.isEmpty, "control: it goes on in an app set to always")
        }
    }

    @Test(.bug(id: "AC-9", "the yes to one cloud provider sends text to another"))
    func thePauseAsksTheProviderPickedNow() {
        var config = Self.ownersConfig()
        config.provider = .bedrock
        #expect(Autocomplete.route(config) == .cloud(.bedrock))
        #expect(ICloudSync.settingsKeys.contains("provider") && !Config.allKeys.contains("autocompleteCloud"), "control")
        config.provider = .openai
        config.openai = ProviderSettings(model: "gpt-small", baseURL: "https://api.openai.com/v1")
        #expect(Autocomplete.route(config) == .cloud(.openai), "AC-9: now \(Autocomplete.route(config))")
        #expect(Autocomplete.Words(language: "en").model(config) == "OpenAI-compatible API · gpt-small")
    }

    static let notesTyped = "我原本计划明天去hiking，"
    static let notesTaken = ["天气不太适合户外活动。", "改天再考虑户外活动。", "明天去图书馆看看书吧。", "图书馆有新书推荐。"]
    static let notesParagraph = notesTyped + notesTaken.joined()
    static let notesEnglishLine = notesParagraph + "\n\nI have an appointment today, "

    static let caretLines: [TrimCase] = [
        TrimCase("图书馆有新书推荐。", after: notesEnglishLine, shows: nil, "AC-12, the owner's: Chinese on the English line"),
        TrimCase("明天去图书馆看看书吧。", after: notesEnglishLine, shows: nil, "AC-12: Chinese on the English line"),
        TrimCase("so I will call you later.", after: notesEnglishLine, shows: "so I will call you later.", "control: English on it"),
        TrimCase(notesTaken[0], after: notesTyped, shows: notesTaken[0], "control, the owner's: a Chinese line with an English word"),
        TrimCase("明天见。", after: notesParagraph + "\nOK", shows: "明天见。", "control: a line with too little to tell by"),
    ]

    @Test(.bug(id: "AC-12", "an English line under a Chinese paragraph is answered in Chinese"), arguments: caretLines)
    func anAnswerIsInTheLanguageOfTheCaretsLine(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }

    @Test(.bug(id: "AC-12", "an English line under a Chinese paragraph gets the Chinese examples"))
    func theOwnersEnglishLineUnderAChineseParagraphGetsTheEnglishExamples() async {
        await withInterfaceLanguage("en") {
            let model = DiagnosisModel { _ in "图书馆有新书推荐。" }
            let f = field(app: "com.apple.Notes", model: model)
            f.host.type("today, ")
            f.place(Self.notesEnglishLine, caret: Self.notesEnglishLine.utf16.count)
            f.pauseEnds()
            #expect(model.prompts == ["<before>I have an appointment today, </before>"])
            let examples = model.requests.first?.examples.map(\.response) ?? []
            #expect(examples == Prompt.autocompleteEnglishExamples.map { String($0.answer.drop { $0 == " " }) },
                    "AC-12: the examples were \(examples)")
            #expect(f.host.ghost == nil, "AC-12: shown \(f.host.ghost.map { "“\($0)”" } ?? "nothing") on the English line")
        }
    }

    static let mail = "Hi Sarah,\n\nThanks for sending the slides. I will review them and get back to you by Friday.\n\n"
    static let copies: [TrimCase] = [
        TrimCase(notesTaken[2], after: notesEnglishLine + notesTaken[3], shows: nil, "AC-13, the owner's: the second on the English line"),
        TrimCase(notesTaken[3], after: notesEnglishLine + notesTaken[3] + notesTaken[2], shows: nil, "AC-13, the owner's: the third"),
        TrimCase(notesTaken[2], after: notesParagraph, shows: nil, "AC-13: a sentence of the paragraph again"),
        TrimCase(" I will review them and get back to you by Friday.", after: mail + "As I said,", shows: nil, "AC-13: in English"),
        TrimCase(notesTaken[1], after: notesTyped + notesTaken[0], shows: notesTaken[1], "control, the owner's: 户外活动 again"),
        TrimCase(notesTaken[2], after: notesTyped + notesTaken[0] + notesTaken[1], shows: notesTaken[2], "control, the owner's: 明天去 again"),
        TrimCase(notesTaken[3], after: notesTyped + notesTaken[0...2].joined(), shows: notesTaken[3], "control, the owner's: 图书馆 again"),
        TrimCase(" get back to you on that.", after: mail + "If anything changes, I will", shows: " get back to you on that.",
                 "control: a phrase of it in a sentence of its own"),
    ]

    @Test(.bug(id: "AC-13", "a sentence already in the text before the caret is shown again"), arguments: copies)
    func anEarlierSentenceWrittenAgainIsNotShown(_ c: TrimCase) {
        #expect(Autocomplete.trimmed(c.raw, before: c.before) == c.shown, "\(c.note)")
    }
}
