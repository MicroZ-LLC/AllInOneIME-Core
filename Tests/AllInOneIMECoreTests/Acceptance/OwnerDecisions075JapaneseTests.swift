import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct OwnerDecisions075JapaneseTests {
    typealias Suite = OwnerDecisions075JapaneseTests

    static let ja = OutputLanguage("ja")

    static let japanese = [
        "東京駅で待ってます", "ありがとう", "カタカナ", "ﾃｽﾄ", "iPhoneを買った", "3時に会いましょう", "日本語の勉強", "ラーメン",
        "コーヒーを飲みたい", "我想喝コーヒー",
        "ぁ", "ゖ", "ゝ", "ゟ", "ァ", "ヺ", "ヽ", "ヿ", "ㇰ", "ㇿ", "ｦ", "ﾝ",
    ]

    static let marksOnly = ["ー", "・", "ー・ー", "東京・大阪", "東京ー"]

    static let kanjiOnly = ["東京", "東京大学", "日本語", "会社"]

    static func config(outputs: [OutputLanguage] = [.english, .chinese], inputs: [Language] = [.chinese, .english]) -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder(inputs)
        config.setOrder(outputs)
        config.chineseCharacters = .simplified
        config.improveTranslates = false
        config.provider = .apple
        config.claudeInBackground = false
        return config
    }

    static func languagesNamed(_ system: String) -> [String] {
        ["Japanese", "English", "Chinese"].compactMap { name in system.range(of: name).map { (name, $0.lowerBound) } }
            .sorted { $0.1 < $1.1 }.map(\.0)
    }

    static func aiRequest(_ text: String, mode: WritingMode, config: Config) -> (spec: AICommand.Spec, system: String) {
        let spec = AICommand.spec(mode, text: text, config: config, language: "en")
        return (spec, AICommand.request(spec, input: text, config: config).system.map(\.text).joined(separator: "\n\n"))
    }

    @Test func kanaMakesATextJapanese() {
        for chinese in [ChineseCharacters.simplified, .taiwan] {
            var config = Suite.config()
            config.chineseCharacters = chinese
            for text in Suite.japanese {
                #expect(config.writtenLanguage(of: text) == Suite.ja, "\(text) (\(chinese)): \(config.writtenLanguage(of: text).code)")
            }
        }
    }

    @Test func japaneseWhateverTheLanguageGiven() {
        for text in Suite.japanese {
            for language in Language.allCases {
                for chinese in ChineseCharacters.allCases {
                    let found = OutputLanguage.of(text, language: language, chinese: chinese)
                    #expect(found == Suite.ja, "\(text) as \(language) (\(chinese)): \(found.code)")
                }
            }
        }
    }

    @Test func theMarksAloneDontMakeATextJapanese() {
        let config = Suite.config()
        for text in Suite.marksOnly {
            #expect(config.writtenLanguage(of: text) != Suite.ja, "\(text): \(config.writtenLanguage(of: text).code)")
        }
    }

    @Test func kanjiAloneStaysChinese() {
        let config = Suite.config()
        for text in Suite.kanjiOnly {
            let found = config.writtenLanguage(of: text)
            #expect(found.isChinese && found != Suite.ja, "\(text): \(found.code)")
        }
    }

    @Test func otherLanguagesAreUnchanged() {
        let config = Suite.config()
        let cases: [(String, OutputLanguage)] = [
            ("这家店的菜很好吃", .chinese), ("这个功能太难用了", .chinese), ("This feature is hard to use", .english),
            ("thank you for the gift", .english), ("오늘 몸이 좀 안 좋아요", OutputLanguage("ko")), ("ㅋㅋ", OutputLanguage("ko")),
            ("आज मेरी तबीयत ठीक नहीं है", OutputLanguage("hi")), ("這個功能太難用了", OutputLanguage("zh-Hant")),
        ]
        for (text, language) in cases {
            #expect(config.writtenLanguage(of: text) == language, "\(text): \(config.writtenLanguage(of: text).code)")
        }
        let french = Suite.config(inputs: [.english, .french])
        #expect(french.writtenLanguage(of: "on se voit demain ?") == OutputLanguage("fr"),
                "\(french.writtenLanguage(of: "on se voit demain ?").code)")
    }

    @Test func noJapaneseInputLanguage() {
        #expect(Language.allCases.map(\.rawValue) == ["zh", "en", "fr", "ko", "hi"], "\(Language.allCases)")
        #expect(Language(rawValue: "ja") == nil)
    }

    @Test func translatingJapaneseGoesIntoEveryOtherOutputLanguage() {
        for text in ["東京駅で待ってます", "ありがとう", "日本語の勉強"] {
            let both = WritingPlan.make(.translate, text: text, config: Suite.config(outputs: [.english, .chinese]))
            #expect(both.input == Suite.ja && both.versions == nil && both.translations == [.english, .chinese] && both.styles.isEmpty,
                    "\(text), [en, zh]: \(both)")
            let english = WritingPlan.make(.translate, text: text, config: Suite.config(outputs: [.english]))
            #expect(english.input == Suite.ja && english.versions == .english && english.translations.isEmpty, "\(text), [en]: \(english)")
            let fromJapanese = WritingPlan.make(.translate, text: text, config: Suite.config(outputs: [Suite.ja, .english]))
            #expect(fromJapanese.input == Suite.ja && fromJapanese.versions == .english && fromJapanese.translations.isEmpty,
                    "\(text), [ja, en]: \(fromJapanese)")
        }
    }

    @Test func theTranslateRequestAsksForEnglishAndChinese() {
        for text in ["東京駅で待ってます", "ありがとう"] {
            let (spec, system) = Suite.aiRequest(text, mode: .translate, config: Suite.config(outputs: [.english, .chinese]))
            #expect(spec.targets == [.english, .chinese], "\(text): \(spec.targets)")
            #expect(Suite.languagesNamed(system) == ["English", "Chinese"], "\(text): \(system)")
        }
    }

    @Test func chineseIsALanguageToTranslateJapaneseInto() {
        let text = "東京駅で待ってます"
        #expect(SessionText.hasTranslationTarget(for: text, config: Suite.config(outputs: [.chinese])), "into Chinese")
        #expect(!SessionText.hasTranslationTarget(for: text, config: Suite.config(outputs: [Suite.ja])), "Japanese alone")
    }

    @Test func improvingJapaneseKeepsItJapanese() {
        for text in ["東京駅で待ってます", "ありがとう"] {
            let config = Suite.config(outputs: [.english, .chinese])
            let plan = WritingPlan.make(.improve, text: text, config: config)
            #expect(plan.input == Suite.ja && plan.versions == Suite.ja && plan.translations.isEmpty, "\(text): \(plan)")
            let (spec, system) = Suite.aiRequest(text, mode: .improve, config: config)
            #expect(spec.input == Suite.ja && spec.targets.isEmpty && spec.prompts.count == 1, "\(text): \(spec)")
            #expect(Suite.languagesNamed(system).first == "Japanese" && !system.contains("Chinese"), "\(text): \(system)")
        }
    }

    @Test func improveAndTranslateTogetherOnJapanese() {
        let text = "東京駅で待ってます", config = Suite.config(outputs: [.english, .chinese])
        let plan = WritingPlan.make(.both, text: text, config: config)
        #expect(plan.input == Suite.ja && plan.versions == nil && plan.translations == [.english, .chinese], "\(plan)")
        let (spec, system) = Suite.aiRequest(text, mode: .both, config: config)
        #expect(spec.input == Suite.ja && spec.targets == [.english, .chinese] && spec.prompts.count == 2, "\(spec)")
        #expect(Suite.languagesNamed(system) == ["Japanese", "English", "Chinese"], "\(system)")
    }

    @Test func japaneseIsAnotherLanguageForEveryInputLanguage() {
        for text in Suite.japanese {
            for main in Language.allCases {
                #expect(OneAt.isOtherLanguage(text, main: main), "\(text), main \(main)")
            }
        }
    }

    @Test func kanjiAloneIsChineseForOneAt() {
        for text in Suite.kanjiOnly {
            #expect(!OneAt.isOtherLanguage(text, main: .chinese), "\(text)")
        }
    }

    @Test func japaneseIsNamedInBothInterfaceLanguages() {
        #expect(Suite.ja.name(in: "zh-Hans") == "日语", "\(Suite.ja.name(in: "zh-Hans"))")
        #expect(Suite.ja.name(in: "en") == "Japanese", "\(Suite.ja.name(in: "en"))")
    }

    @Test func theActionLineSaysWhatHappensToJapanese() {
        let config = Suite.config(outputs: [.english, .chinese])
        let (en, zh) = (InterfaceWords(language: "en"), InterfaceWords(language: "zh-Hans"))
        for text in ["東京駅で待ってます", "ありがとう"] {
            let input = config.language(of: text)
            #expect(en.action(.translate, input: input, config: config, text: text) == "translate to English, Chinese",
                    "\(text): \(en.action(.translate, input: input, config: config, text: text))")
            #expect(zh.action(.translate, input: input, config: config, text: text) == "翻译成英文、中文",
                    "\(text): \(zh.action(.translate, input: input, config: config, text: text))")
            #expect(en.action(Command.translate, input: input, config: config, text: text) == "translate to English, Chinese",
                    "\(text): \(en.action(Command.translate, input: input, config: config, text: text))")
            #expect(en.action(.improve, input: input, config: config, text: text) == "polish",
                    "\(text): \(en.action(.improve, input: input, config: config, text: text))")
            #expect(zh.action(.improve, input: input, config: config, text: text) == "润色",
                    "\(text): \(zh.action(.improve, input: input, config: config, text: text))")
            #expect(en.action(Command.improve, input: input, config: config, text: text) == "polish",
                    "\(text): \(en.action(Command.improve, input: input, config: config, text: text))")
        }
    }

    @Test func translateAsYouTypeTranslatesAJapaneseDraft() {
        let cases: [(String, OutputLanguage, Bool)] = [
            ("東京駅で待ってます", .chinese, true), ("ありがとう", .chinese, true), ("日本語の勉強", .chinese, true),
            ("東京駅で待ってます", Suite.ja, false), ("ありがとう", Suite.ja, false),
        ]
        for (text, target, translated) in cases {
            let c = Composer(engine: FakeEngine(), actionKey: .enter)
            c.commands = Command.builtins
            c.chineseCharacters = .simplified
            _ = c.setTranslateMode(TranslateMode.Session(target: target))
            c.setInputMode(.english)
            for character in text { _ = c.handleKeyDown(k(String(character))) }
            #expect(c.draft == text, "\(text): the draft \(c.draft)")
            let effects = c.handleKeyDown(enterKey).effects
            let sent = effects.compactMap { effect -> String? in
                if case let .startTranslateMode(input, _, _) = effect { return input }
                return nil
            }
            if translated {
                #expect(sent == [text] && commits(effects).isEmpty, "\(text) into \(target.code): \(effects)")
            } else {
                #expect(sent.isEmpty && commits(effects) == [text], "\(text) into \(target.code): \(effects)")
            }
        }
    }

    final class Model: AppleModelBackend, @unchecked Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["de", "en", "es", "fr", "ja", "ko", "zh"]
        private let asked = Locked<[AppleModelRequest]>(initialState: [])

        var requests: [AppleModelRequest] { asked.withLock { $0 } }

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            asked.withLock { $0.append(request) }
            return AsyncThrowingStream { continuation in
                continuation.yield(AppleModelSnapshot(text: "OK"))
                continuation.finish()
            }
        }
    }

    final class Field {
        let host: FakeHost
        let model = Model()

        init(english: Bool = false, selected: String? = nil, config: Config = Suite.config()) {
            let fixed = config
            let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model)
            var services = SessionServices(converter: converter, loadSettings: { fixed })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            host = FakeHost(services: services)
            host.app = "com.example.editor"
            if let selected {
                host.document = selected
                host.selection = 0..<(selected as NSString).length
            }
            host.focus()
            if english { host.composer.setInputMode(.english) }
        }

        func pick(_ name: String) {
            host.type("@" + name)
            host.press(FakeHost.tab)
        }

        func paste(_ text: String) {
            host.clipboard = .text(text)
            host.press(FakeHost.controlV)
        }

        func returnSends() -> AppleModelRequest? {
            host.press(FakeHost.enter)
            host.settle(timeout: 5) { !model.requests.isEmpty }
            return model.requests.first
        }

        var panelText: String {
            guard let panel = host.panel else { return "" }
            let status: String
            switch panel.status {
            case .none: status = ""
            case let .loading(text), let .hint(text), let .error(text): status = text
            case let .list(text, items): status = ([text] + items).joined(separator: " ")
            }
            return (panel.rows.flatMap { [$0.text, $0.comment] } + panel.header
                    + [status, panel.input?.text ?? "", panel.candidates ?? "", panel.detail ?? "", panel.footer]).joined(separator: " ")
        }

        var kinds: [String] {
            let names = Command.builtins.map(\.name) + [Command.edit.name]
            return (host.panel?.rows ?? []).map { row in
                for part in [row.text, row.comment] {
                    let bare = part.trimmingCharacters(in: .whitespaces)
                    if names.contains(bare) { return bare }
                    let characters = Array(part)
                    for (index, character) in characters.enumerated() where character == "@" {
                        let name = String(characters[(index + 1)...].prefix { $0.isASCII && $0.isLetter })
                        if names.contains(name) { return name }
                    }
                }
                return row.text
            }
        }
    }

    @Test func translateOnAJapaneseSelection() async {
        await withInterfaceLanguage("en") {
            let field = Field(selected: "東京駅で待ってます")
            field.pick("translate")
            #expect(field.panelText.contains("translate to English, Chinese"), "\(field.panelText)")
            let sent = field.returnSends()
            let instructions = sent?.instructions ?? ""
            #expect(Suite.languagesNamed(instructions).prefix(2) == ["English", "Chinese"] && !instructions.contains("Japanese"),
                    "\(instructions)")
        }
    }

    @Test func improveOnAJapaneseSelection() async {
        await withInterfaceLanguage("en") {
            let field = Field(selected: "東京駅で待ってます")
            field.pick("improve")
            #expect(field.panelText.contains("polish") && !field.panelText.contains("translate to"), "\(field.panelText)")
            let sent = field.returnSends()
            let instructions = sent?.instructions ?? ""
            #expect(Suite.languagesNamed(instructions).first == "Japanese" && !instructions.contains("Chinese"), "\(instructions)")
        }
    }

    @Test func translatePastedJapanese() async {
        await withInterfaceLanguage("en") {
            let field = Field(english: true)
            field.pick("translate")
            field.paste("東京駅で待ってます")
            #expect(field.host.composer.draft == "@translate 東京駅で待ってます", "\(field.host.composer.draft)")
            let sent = field.returnSends()
            let instructions = sent?.instructions ?? ""
            #expect(Suite.languagesNamed(instructions).prefix(2) == ["English", "Chinese"] && !instructions.contains("Japanese"),
                    "\(instructions)")
        }
    }

    @Test func oneAtOnAJapaneseSelectionPutsTranslateFirst() async {
        await withInterfaceLanguage("en") {
            for text in ["東京駅で待ってます", "日本語の勉強", "ありがとう"] {
                let field = Field(selected: text)
                field.host.type("@")
                #expect(field.kinds.first == "translate", "\(text): \(field.kinds) \(field.panelText)")
                let sent = field.returnSends()
                let instructions = sent?.instructions ?? ""
                #expect(Suite.languagesNamed(instructions).prefix(2) == ["English", "Chinese"] && !instructions.contains("Japanese"),
                        "\(text): \(instructions)")
            }
        }
    }

    @Test func oneAtWithJapaneseTypedOrPastedPutsAskAIFirstThenTranslate() async {
        await withInterfaceLanguage("en") {
            for text in ["東京駅で待ってます", "日本語の勉強"] {
                let typed = Field(english: true)
                typed.host.type("@" + text)
                #expect(typed.host.composer.draft == "@" + text, "typed \(text): \(typed.host.composer.draft)")
                #expect(typed.kinds.first == "question" && Array(typed.kinds.dropFirst().prefix(1)) == ["translate"],
                        "typed \(text): \(typed.kinds) \(typed.panelText)")

                let pasted = Field(english: true)
                pasted.host.type("@" + String(text.prefix(2)))
                pasted.paste(String(text.dropFirst(2)))
                #expect(pasted.host.composer.draft == "@" + text, "pasted \(text): \(pasted.host.composer.draft)")
                #expect(pasted.kinds.first == "question" && Array(pasted.kinds.dropFirst().prefix(1)) == ["translate"],
                        "pasted \(text): \(pasted.kinds) \(pasted.panelText)")
            }
        }
    }

    @Test func oneAtOnAKanjiOnlySelectionImprovesFirst() async {
        await withInterfaceLanguage("en") {
            let field = Field(selected: "東京大学")
            field.host.type("@")
            #expect(field.kinds.first == "improve", "\(field.kinds) \(field.panelText)")
        }
    }
}
