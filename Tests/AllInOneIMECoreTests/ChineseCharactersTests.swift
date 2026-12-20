import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct ChineseCharactersTests {
    struct Languages: UserLanguages { var preferred: [String] }

    func preferring<T>(_ languages: [String], _ body: () throws -> T) rethrows -> T {
        try Platform.$override.withValue(Platform(userLanguages: Languages(preferred: languages)), operation: body)
    }

    func config(_ characters: ChineseCharacters?, outputs: [OutputLanguage] = [.english]) -> Config {
        var config = Config.default
        config.inputLanguages = [.chinese, .english]
        config.setOrder(outputs)
        config.chineseCharacters = characters
        return config
    }

    @Test func theSystemsLanguagesDecideUntilOneIsPicked() {
        let cases: [([String], ChineseCharacters)] = [
            (["zh-Hans-CN"], .simplified), (["zh-CN"], .simplified), (["zh"], .simplified),
            (["zh-Hant-TW"], .taiwan), (["zh-TW"], .taiwan), (["zh_TW"], .taiwan), (["zh-Hant"], .taiwan),
            (["zh-MO"], .taiwan), (["zh-Hant-MO"], .taiwan),
            (["zh-HK"], .hongkong), (["zh-Hant-HK"], .hongkong), (["zh_HK"], .hongkong),
            (["zh-Hans-HK"], .simplified),
            (["en-US", "zh-Hant-TW"], .taiwan), (["ja-JP", "zh-HK", "zh-Hans"], .hongkong),
            (["en-US", "fr-FR"], .simplified), ([], .simplified),
        ]
        for (languages, characters) in cases {
            #expect(ChineseCharacters.preferred(from: languages) == characters, "\(languages)")
        }
        let config = self.config(nil)
        #expect(preferring(["zh-Hant-TW", "en"]) { config.typedChinese } == .taiwan)
        #expect(preferring(["zh-HK"]) { config.typedChinese } == .hongkong)
        #expect(preferring(["en-US", "zh-Hans-CN"]) { config.typedChinese } == .simplified)
        #expect(preferring(["zh-Hant-TW"]) { self.config(.simplified).typedChinese } == .simplified)
        #expect(preferring(["en-US"]) { self.config(.hongkong).typedChinese } == .hongkong)
    }

    @Test func keptInTheConfigOnlyOncePicked() throws {
        func decode(_ text: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(text.utf8)) }
        #expect(try decode("{}").chineseCharacters == nil)
        #expect(try decode(#"{"chineseCharacters": "taiwan"}"#).chineseCharacters == .taiwan)
        #expect(try decode(#"{"chineseCharacters": "hongkong"}"#).chineseCharacters == .hongkong)
        #expect(try decode(#"{"chineseCharacters": "simplified"}"#).chineseCharacters == .simplified)
        #expect(try decode(#"{"chineseCharacters": "macau"}"#).chineseCharacters == nil)
        #expect(try decode(#"{"chineseCharacters": 2}"#).chineseCharacters == nil)
        let unset = String(decoding: try JSONEncoder().encode(Config.default), as: UTF8.self)
        #expect(!unset.contains("chineseCharacters"))
        var picked = Config.default
        picked.chineseCharacters = .hongkong
        let text = String(decoding: try JSONEncoder().encode(picked), as: UTF8.self)
        #expect(text.contains(#""chineseCharacters":"hongkong""#))
        #expect(Config.allKeys.contains("chineseCharacters"))
    }

    @Test func syncedThroughICloud() {
        let env = ICloudSync.Environment()
        #expect(ICloudSync.category(of: "chineseCharacters") == .settings)
        #expect(ICloudSync.problem("chineseCharacters", .string("taiwan"), environment: env) == nil)
        #expect(ICloudSync.problem("chineseCharacters", .string("macau"), environment: env) == .unknownValue)
        #expect(ICloudSync.problem("chineseCharacters", .bool(true), environment: env) == .wrongType)
        #expect(ICloudSync.problem("chineseCharacters", nil, environment: env) == nil)
        let applied = ICloudSync.applying(["chineseCharacters": .string("taiwan")], to: config(nil), environment: env)
        #expect(applied.config.chineseCharacters == .taiwan && applied.applied == ["chineseCharacters"])
    }

    @Test func inTheSettingsDocument() throws {
        let folder = TestScratch.temporary("characters-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"inputLanguages": ["zh", "en"]}"#.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .windows, library: library)
        try preferring(["zh-Hant-HK"]) {
            let input = try #require(service.document().sections.first { $0.id == "input" })
            let ids = input.fields.map(\.id)
            let field = try #require(input.fields.first { $0.id == "chineseCharacters" })
            #expect(ids.firstIndex(of: "chineseCharacters").map { $0 + 1 } == ids.firstIndex(of: "fuzzyPinyin"))
            #expect(field.kind == .choice && field.value == .string("hongkong"))
            #expect(field.choices?.map(\.value) == [.string("simplified"), .string("taiwan"), .string("hongkong")])
            #expect(try service.set("chineseCharacters", to: .string("taiwan")).get() == ())
            #expect(try Config.load(from: url).chineseCharacters == .taiwan)
            #expect(service.set("chineseCharacters", to: .string("macau")).isSuccess == false)
            let writing = try #require(service.document().sections.first { $0.id == "writing" })
            let zh = writing.fields.first { $0.id == "outputLanguages" }?.choices?.first { $0.value == .string("zh") }
            #expect(zh?.label == OutputLanguage.chinese.name(in: UIText.language, typing: .taiwan)
                        && zh?.label != OutputLanguage.chinese.name(in: UIText.language), "\(String(describing: zh))")
        }
        try Data(#"{"inputLanguages": ["en"]}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
        #expect(service.document().field("chineseCharacters") == nil)
    }

    let schema = """
    schema:
      schema_id: rime_ice
    switches:
      - name: ascii_mode
        states: [ 中, Ａ ]
      - name: ascii_punct  # 中英标点
        states: [ ¥, $ ]
      - name: traditionalization
        states: [ 简, 繁 ]
      - name: emoji
        states: [ 💀, 😄 ]
        reset: 1
    speller:
      alphabet: abc
      algebra:
        - abbrev/^([a-z]).+$/$1/
    traditionalize:
      option_name: traditionalization
      opencc_config: s2t.json
    """

    @Test func theSwitchIsFoundByItsName() {
        #expect(ChineseCharacters.switchIndex("traditionalization", inSchema: schema) == 2)
        #expect(ChineseCharacters.switchIndex("ascii_mode", inSchema: schema) == 0)
        #expect(ChineseCharacters.switchIndex("emoji", inSchema: schema) == 3)
        #expect(ChineseCharacters.switchIndex("full_shape", inSchema: schema) == nil)
        let braces = "switches:\n- { name: ascii_mode, states: [中, A] }\n- {name: traditionalization, reset: 0}\nengine:\n  - x\n"
        #expect(ChineseCharacters.switchIndex("traditionalization", inSchema: braces) == 1)
        #expect(ChineseCharacters.switchIndex("traditionalization", inSchema: "speller:\n  alphabet: abc\n") == nil)
    }

    @Test func thePatchLines() throws {
        #expect(ChineseCharacters.simplified.patch(schema: schema) == nil)
        let taiwan = try #require(ChineseCharacters.taiwan.patch(schema: schema))
        #expect(taiwan == """
              # Traditional (Taiwan) characters: Settings → Input → Chinese → Characters.
              switches/@2/reset: 1
              traditionalize/opencc_config: s2twp.json
              "punctuator/half_shape/\\"": { pair: [ "「", "」" ] }
              "punctuator/half_shape/'": { pair: [ "『", "』" ] }
              "punctuator/full_shape/\\"": { pair: [ "「", "」" ] }
              "punctuator/full_shape/'": { pair: [ "『", "』" ] }

            """)
        #expect(ChineseCharacters.hongkong.patch(schema: schema)?.contains("traditionalize/opencc_config: s2hk.json\n") == true)
        #expect(ChineseCharacters.taiwan.patch(schema: "speller:\n  alphabet: abc\n") == nil)
        #expect(ChineseCharacters.allCases.compactMap(\.openCCConfig).allSatisfy(ChineseCharacters.openCCFiles.contains))
    }

    @Test func writtenWithFuzzyPinyin() throws {
        let dir = TestScratch.temporary("characters-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let schemaURL = dir.appendingPathComponent("rime_ice.schema.yaml")
        try schema.write(to: schemaURL, atomically: true, encoding: .utf8)
        let user = dir.appendingPathComponent("user")
        let file = user.appendingPathComponent(FuzzyPinyin.fileName)
        func text() throws -> String { try String(contentsOf: file, encoding: .utf8) }
        func apply(_ ids: [String], _ characters: ChineseCharacters) throws -> FuzzyPinyin.Outcome {
            try FuzzyPinyin.apply(ids, characters: characters, schema: schemaURL, userDir: user)
        }
        #expect(try apply([], .simplified) == .unchanged)
        #expect(try apply([], .taiwan) == .written)
        #expect(try text() == FuzzyPinyin.marker + "\npatch:\n" + ChineseCharacters.taiwan.patch(schema: schema)!)
        #expect(try apply([], .taiwan) == .unchanged)
        #expect(try apply(["n-l"], .taiwan) == .written)
        let both = try text()
        #expect(both.hasPrefix(FuzzyPinyin.marker + "\npatch:\n  speller/algebra:\n") && both.contains("\"derive/^n/l/\"")
                && both.hasSuffix(ChineseCharacters.taiwan.patch(schema: schema)!))
        #expect(try apply(["n-l"], .hongkong) == .written && text().contains("opencc_config: s2hk.json"))
        #expect(try apply(["n-l"], .simplified) == .written && !text().contains("opencc"))
        #expect(try apply([], .simplified) == .removed && !FileManager.default.fileExists(atPath: file.path))
        try "patch:\n  menu/page_size: 9\n".write(to: file, atomically: true, encoding: .utf8)
        #expect(try apply([], .taiwan) == .userFile)
        #expect(try apply([], .simplified) == .unchanged)
        #expect(try text() == "patch:\n  menu/page_size: 9\n")
    }

    @Test func keptWithThePersonalDictionaries() throws {
        let dir = TestScratch.temporary("characters-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let user = dir.appendingPathComponent("user")
        try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
        let schemaURL = dir.appendingPathComponent("rime_ice.schema.yaml")
        try (schema + "\ntranslator:\n  dictionary: rime_ice\n").write(to: schemaURL, atomically: true, encoding: .utf8)
        try "---\nname: rime_ice\nversion: \"1\"\nsort: by_weight\n...\n你好\tni hao\t1000\n"
            .write(to: dir.appendingPathComponent("rime_ice.dict.yaml"), atomically: true, encoding: .utf8)
        let source = dir.appendingPathComponent("team.dict.yaml")
        try "---\nname: team\nversion: \"1\"\n...\n霁鸢星槎\tji yuan xing cha\n".write(to: source, atomically: true, encoding: .utf8)
        let store = PersonalDictionaryStore(userDirectory: user, schema: schemaURL)
        let file = user.appendingPathComponent(FuzzyPinyin.fileName)
        func text() throws -> String { try String(contentsOf: file, encoding: .utf8) }
        let taiwan = try #require(ChineseCharacters.taiwan.patch(schema: String(contentsOf: schemaURL, encoding: .utf8)))

        _ = try store.importDictionary(from: source, fuzzyPinyin: ["n-l"], characters: .taiwan)
        var written = try text()
        #expect(written.hasPrefix(FuzzyPinyin.marker + "\n# And the personal dictionaries (Settings → Input → Chinese).\npatch:\n  speller/algebra:\n")
                && written.contains("\"derive/^n/l/\"")
                && written.contains("  translator/dictionary: allinoneime_personal\n") && written.hasSuffix(taiwan), "\(written)")
        #expect(try store.applyFuzzyPinyin([], characters: .taiwan) == .written)
        written = try text()
        #expect(!written.contains("speller/algebra") && written.contains("translator/dictionary") && written.hasSuffix(taiwan), "\(written)")
        #expect(try store.applyFuzzyPinyin([], characters: .hongkong) == .written && text().contains("opencc_config: s2hk.json"))
        #expect(try store.applyFuzzyPinyin([], characters: .simplified) == .written && !text().contains("opencc"))
        let second = dir.appendingPathComponent("more.dict.yaml")
        try "---\nname: more\nversion: \"1\"\n...\n星槎\txing cha\n".write(to: second, atomically: true, encoding: .utf8)
        _ = try store.importDictionary(from: second, fuzzyPinyin: [], characters: .hongkong)
        #expect(try text().contains("translator/dictionary") && text().contains("opencc_config: s2hk.json"))
        try store.removeDictionary(named: "more", fuzzyPinyin: [], characters: .taiwan)
        #expect(try text().contains("translator/dictionary") && text().hasSuffix(taiwan))
        try store.removeDictionary(named: "team", fuzzyPinyin: [], characters: .taiwan)
        #expect(try text() == FuzzyPinyin.marker + "\npatch:\n" + taiwan)
        try store.removeDictionary(named: "team", fuzzyPinyin: [], characters: .simplified)
        #expect(try text() == FuzzyPinyin.marker + "\npatch:\n" + taiwan)
    }

    @Test func theCandidatesFollowTheSystemsLanguages() {
        let written = ChineseCharacters.Written()
        let absent = config(nil)
        #expect(preferring(["zh-Hant-TW"]) { written.changed(absent) } == .taiwan, "not written yet: whatever an earlier launch left")
        written.wrote(.simplified)
        #expect(preferring(["zh-Hans-CN"]) { written.changed(absent) } == nil)
        #expect(preferring(["zh-Hant-TW", "en"]) { written.changed(absent) } == .taiwan)
        #expect(preferring(["zh-Hant-TW", "en"]) { written.changed(absent) } == nil, "asked once")
        #expect(preferring(["zh-HK"]) { written.changed(absent) } == .hongkong)
        #expect(preferring(["en-US"]) { written.changed(absent) } == .simplified)
        written.wrote(.taiwan)
        #expect(preferring(["en-US"]) { written.changed(self.config(.taiwan)) } == nil)
        #expect(preferring(["zh-Hant-TW"]) { written.changed(self.config(.simplified)) } == .simplified)
    }

    @Test func chineseTypedInTraditionalCharactersIsTraditionalChinese() {
        #expect(OutputLanguage(.chinese, chinese: .simplified) == .chinese)
        #expect(OutputLanguage(.chinese, chinese: .taiwan).code == "zh-Hant-TW")
        #expect(OutputLanguage(.chinese, chinese: .hongkong).code == "zh-Hant-HK")
        #expect(OutputLanguage(.english, chinese: .taiwan) == .english)
        #expect(config(.taiwan).typedLanguage(.chinese) == .traditionalTaiwan)
        #expect(OutputLanguage.chinese.promptName == "Simplified Chinese")
        #expect(OutputLanguage.traditionalTaiwan.promptName == "Traditional Chinese (Taiwan)")
        #expect(OutputLanguage.traditionalHongKong.promptName == "Traditional Chinese (Hong Kong)")
        #expect(OutputLanguage.traditionalTaiwan.name(in: "zh-Hans") == "繁体中文（台湾）")
        #expect(OutputLanguage.traditionalHongKong.name(in: "en") == "Traditional Chinese (Hong Kong)")
        let hant = OutputLanguage("zh-Hant")
        #expect(Language.chinese.matches(hant, chinese: .taiwan) && Language.chinese.matches(hant, chinese: .hongkong))
        #expect(!Language.chinese.matches(.chinese, chinese: .taiwan) && !Language.chinese.matches(hant))
        #expect(Language.chinese.matches(.chinese) && Language.english.matches(.english, chinese: .taiwan))
        #expect(OutputLanguage.traditionalTaiwan.isSame(as: hant) && !OutputLanguage.traditionalTaiwan.isSame(as: .chinese))
        #expect(!OutputLanguage.chinese.isTraditionalChinese && OutputLanguage.traditionalHongKong.isTraditionalChinese)
        #expect(!OutputLanguage("ja").isChinese)
        #expect(config(.taiwan, outputs: [hant]).hasLanguageToTranslateInto)
        var only = config(.taiwan, outputs: [hant])
        only.inputLanguages = [.chinese]
        #expect(!only.hasLanguageToTranslateInto)
        only.chineseCharacters = .simplified
        #expect(only.hasLanguageToTranslateInto)
    }

    @Test func theInputsName() {
        #expect(SessionText.inputName(.chinese, language: "zh-Hans") == "中文")
        #expect(SessionText.inputName(.chinese, language: "zh-Hans", chinese: .taiwan) == "中文（繁體）")
        #expect(SessionText.inputName(.chinese, language: "en", chinese: .hongkong) == "Chinese (Traditional)")
        #expect(SessionText.inputName(.english, language: "en", chinese: .taiwan) == "English")
        #expect(SessionText.inputName(.language(.chinese), language: "zh-Hans", coding: nil, chinese: .taiwan) == "中文（繁體）")
        #expect(ChineseCharacters.allCases.map { $0.name(in: "zh-Hans") } == ["简体", "繁體（台灣）", "繁體（香港）"])
        #expect(ChineseCharacters.allCases.map { $0.name(in: "en") } == ["Simplified", "Traditional (Taiwan)", "Traditional (Hong Kong)"])
    }

    @Test func theLearnedListNamesTraditional() {
        let learned = LearnedStore(file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        learned.corrected("com.tinyspeck.slackmacgap", to: .language(.chinese))
        learned.corrected("com.tinyspeck.slackmacgap", to: .language(.chinese))
        func row(_ chinese: ChineseCharacters) -> String { learned.items(appName: { _ in "Slack" }, chinese: chinese).first?.text ?? "" }
        let traditional = ["zh-Hans", "en"].map { SessionText.inputName(.chinese, language: $0, chinese: .taiwan) }
        #expect(traditional.contains { row(.taiwan).contains($0) }, "\(row(.taiwan))")
        #expect(!traditional.contains { row(.simplified).contains($0) }, "\(row(.simplified))")
    }

    @Test func improveKeepsTraditional() {
        let request = Prompt.request(for: "這個方案還不夠好", mode: .improve, config: config(.taiwan))
        let system = request.system.first?.text ?? ""
        #expect(system.contains("It is written in Traditional Chinese (Taiwan); keep that language and its characters"))
        #expect(!system.contains("Simplified") && !system.contains("Target language"))
        let examples = request.messages.dropLast().compactMap(\.content.first?.text).joined(separator: "\n")
        #expect(request.messages.count > 1 && examples.contains("這個功能太難用了") && examples.contains("這個功能用起來太彆扭了。"))
        #expect(examples.contains("明天的會議我可能無法參加") && examples.contains("主管認為該方案仍有待完善"))
        #expect(!examples.contains { "这个说会们团么对时发" .contains($0) }, "\(examples)")
        #expect(Prompt.version == 9)
        let hongKong = Prompt.request(for: "這個方案還不夠好", mode: .improve, config: config(.hongkong)).system.first?.text ?? ""
        #expect(hongKong.contains("It is written in Traditional Chinese (Hong Kong); keep that language and its characters"))
        let simplified = Prompt.request(for: "这个方案还不够好", mode: .improve, config: config(.simplified))
        #expect((simplified.system.first?.text ?? "").contains("It is written in Simplified Chinese; keep that language and its characters"))
        #expect(simplified.messages.compactMap(\.content.first?.text).contains("这个功能太难用了"))
    }

    @Test func translatingIntoTraditionalChinese() {
        let hant = OutputLanguage("zh-Hant")
        let traditional = WritingPlan.make(.translate, text: "這個方案", config: config(.taiwan, outputs: [hant, .english]))
        #expect(traditional.input == .traditionalTaiwan && traditional.versions == .english && traditional.translations.isEmpty)
        let polished = WritingPlan.make(.translate, text: "這個方案", config: config(.taiwan, outputs: [hant]))
        #expect(polished.versions == .traditionalTaiwan)
        let simplified = WritingPlan.make(.translate, text: "这个方案", config: config(.simplified, outputs: [hant]))
        #expect(simplified.input == .chinese && simplified.versions == hant)
        let request = Prompt.request(for: "this plan isn't good enough", mode: .translate, config: config(.taiwan, outputs: [hant]))
        let texts = request.messages.compactMap(\.content.first?.text)
        let answered = request.messages.filter { $0.role == "assistant" }.compactMap(\.content.first?.text)
            .flatMap { ConversionResult(versions: [CandidateLine($0)]).aiCommandVersions() }
        #expect(texts.contains("這個功能太難用了") && answered.contains { $0.hasPrefix("這個功能") }, "\(texts)")
        #expect(!answered.contains { text in text.contains { "这个说会们团么对时发".contains($0) } }, "\(answered)")
        #expect((request.system.first?.text ?? "").contains("Target language: Traditional Chinese. Give 3 versions in Traditional Chinese."))
        let words = InterfaceWords(language: "en")
        let polish = words.action(.translate, input: .chinese, config: config(.taiwan, outputs: [hant]))
        let translate = words.action(.translate, input: .chinese, config: config(.simplified, outputs: [hant]))
        #expect(polish == "polish" && translate == "translate to Traditional Chinese", "\(polish) | \(translate)")
        #expect(SessionText.hasTranslationTarget(for: "這個", config: config(.taiwan, outputs: [hant])) == false)
        #expect(SessionText.hasTranslationTarget(for: "这个", config: config(.simplified, outputs: [hant])))
    }

    @Test func theTextsOwnCharactersSayWhichChineseItIs() {
        #expect(ChineseCharacters.writtenTraditional("这个功能太难用了，下个版本再改吧") == false)
        #expect(ChineseCharacters.writtenTraditional("這個功能太難用了") == true)
        #expect(ChineseCharacters.writtenTraditional("台灣很美") == true && ChineseCharacters.writtenTraditional("台湾很美") == false)
        #expect(ChineseCharacters.writtenTraditional("香港很美") == nil && ChineseCharacters.writtenTraditional("皇后很美") == nil)
        #expect(ChineseCharacters.writtenTraditional("hello") == nil && ChineseCharacters.writtenTraditional("") == nil)
        #expect(ChineseCharacters.writtenTraditional("他說「这个」這個版本還是太難用了") == true)
        #expect(ChineseCharacters.writtenTraditional("今日温度好高") == false)
        #expect(ChineseCharacters.writtenTraditional("今日温度好高", chinese: .hongkong) == nil)
        #expect(ChineseCharacters.writtenTraditional("今日温度好高", chinese: .taiwan) == false)
        #expect(ChineseCharacters.writtenTraditional("今日温度好高，記得脱咗件外套先", chinese: .hongkong) == true)
        #expect(ChineseCharacters.writtenTraditional("今天温度很高，记得多喝水", chinese: .hongkong) == false)
        #expect(ChineseCharacters.writtenTraditional("瞓着咗") == false)
        #expect(ChineseCharacters.writtenTraditional("瞓着咗", chinese: .hongkong) == nil)
        #expect(ChineseCharacters.writtenTraditional("今日温度好高，要着多件衫", chinese: .hongkong) == nil)
        #expect(ChineseCharacters.writtenTraditional("我等着你回来", chinese: .hongkong) == false)
        #expect(ChineseCharacters.writtenTraditional("睡着了", chinese: .taiwan) == false)
        #expect(ChineseCharacters.writtenTraditional("他很沉默") == false)
        #expect(ChineseCharacters.writtenTraditional("他很沉默", chinese: .taiwan) == nil)
        #expect(ChineseCharacters.writtenTraditional("喂，你喺邊度", chinese: .hongkong) == true)
        #expect(ChineseCharacters.writtenTraditional("他很沉默，什么都不说", chinese: .taiwan) == false)
        let hant = OutputLanguage("zh-Hant")
        let taiwan = config(.taiwan, outputs: [.english, hant])
        #expect(taiwan.writtenLanguage(of: "这个功能太难用了") == .chinese)
        #expect(taiwan.writtenLanguage(of: "這個功能太難用了") == .traditionalTaiwan && taiwan.writtenLanguage(of: "香港很美") == .traditionalTaiwan)
        let simplified = config(.simplified, outputs: [.english, .chinese])
        #expect(simplified.writtenLanguage(of: "這個功能太難用了") == hant && simplified.writtenLanguage(of: "香港很美") == .chinese)
        #expect(simplified.writtenLanguage(of: "this is fine") == .english)
        #expect(WritingPlan.make(.translate, text: "这个功能太难用了", config: taiwan).translations == [.english, hant])
        #expect(WritingPlan.make(.translate, text: "這個功能太難用了", config: simplified).translations == [.english, .chinese])
        #expect(WritingPlan.make(.translate, text: "这个功能太难用了", config: simplified).versions == .english)
        let examples = Prompt.request(for: "这个功能太难用了", mode: .translate, config: config(.taiwan)).messages.dropLast()
            .compactMap(\.content.first?.text).joined(separator: "\n")
        #expect(examples.contains("这个功能太难用了") && !examples.contains("這個功能"), "\(examples)")
        #expect(InterfaceWords(language: "en").action(.translate, input: .chinese, config: taiwan, text: "这个功能太难用了")
                    == "translate to English, Traditional Chinese")
        #expect(SessionText.hasTranslationTarget(for: "这个", config: config(.taiwan, outputs: [hant])))
        #expect(!SessionText.hasTranslationTarget(for: "這個", config: config(.taiwan, outputs: [hant])))
        #expect(SessionText.hasTranslationTarget(for: "這個", config: config(.simplified, outputs: [.chinese])))
        #expect(TranslateMode.plan(for: "这个", target: hant, config: taiwan).input == .chinese)
    }

    @Test func japaneseTextIsJapaneseWhateverTheSetting() {
        let japanese = ["日本の学校に来た", "会社に行きます", "日本語の勉強", "東京駅で待っています", "ﾃｽﾄの結果"]
        for text in japanese { #expect(ChineseCharacters.writtenTraditional(text) == nil, "\(text)") }
        let taiwan = config(.taiwan, outputs: [.english]), simplified = config(.simplified, outputs: [.english])
        for text in japanese {
            #expect(taiwan.writtenLanguage(of: text) == .japanese, "\(text)")
            #expect(simplified.writtenLanguage(of: text) == .japanese, "\(text)")
        }
        #expect(ChineseCharacters.writtenTraditional("会社") == false && ChineseCharacters.writtenTraditional("東京駅") == true)
    }

    @Test func simplifiedChineseIsNamedSoForTraditionalTypers() {
        #expect(OutputLanguage.chinese.name(in: "zh-Hans", typing: .taiwan) == "简体中文")
        #expect(OutputLanguage.chinese.name(in: "en", typing: .hongkong) == "Simplified Chinese")
        #expect(OutputLanguage.chinese.name(in: "fr", typing: .taiwan) == "chinois simplifié")
        #expect(OutputLanguage.chinese.name(in: "zh-Hans", typing: .simplified) == "中文")
        #expect(OutputLanguage.chinese.name(in: "en", typing: .simplified) == "Chinese")
        #expect(OutputLanguage("ja").name(in: "en", typing: .taiwan) == "Japanese")
        let chip = TranslateMode.Chip(source: .chinese, target: .chinese, choices: [.english, .chinese], chinese: .taiwan)
        #expect(chip.text == "繁 → 简" && chip.sourceTag == "ZH-HANT" && chip.targetTag == "ZH-HANS")
        #expect(TranslateMode.Chip(source: .english, target: .chinese).text == "英 → 中")
        #expect(TranslateMode.Chip(source: .english, target: .chinese).targetTag == "ZH")
        #expect(PanelPresenter.chipModel(chip, notice: nil, language: "en").rows.map(\.text) == ["English", "Simplified Chinese"])
        #expect(InterfaceWords(language: "zh-Hans").action(.translate, input: .chinese, config: config(.taiwan, outputs: [.chinese]))
                    == "翻译成简体中文")
        #expect(InterfaceWords(language: "zh-Hans").action(.translate, input: .english, config: config(.simplified, outputs: [.chinese]))
                    == "翻译成中文")
    }

    @Test func translateAsYouTypeIntoWhatIsTypedNowGivesWay() {
        let hant = OutputLanguage("zh-Hant")
        var config = config(.simplified, outputs: [hant, .english])
        var state = TranslateMode.State()
        func follow(_ chinese: ChineseCharacters) -> Bool {
            state.follow(outputs: config.outputLanguages, inputs: config.inputLanguages, chinese: chinese)
        }
        #expect(state.enter(last: hant, config: config)?.target == hant)
        #expect(follow(.simplified) == false)
        #expect(follow(.taiwan) && state.session?.target == .english)
        state.retarget(hant)
        #expect(follow(.taiwan) == false && state.session?.target == hant)
        config.setOrder([OutputLanguage.chinese, .english])
        config.chineseCharacters = .hongkong
        state = TranslateMode.State()
        #expect(state.enter(last: .chinese, config: config)?.target == .chinese)
        #expect(follow(.simplified) && state.session?.target == .english)
        config.setOrder([hant])
        config.chineseCharacters = .simplified
        state = TranslateMode.State()
        #expect(state.enter(last: nil, config: config)?.target == hant)
        #expect(follow(.hongkong) && !state.isOn)
        config.setOrder([OutputLanguage.chinese])
        state = TranslateMode.State()
        #expect(state.enter(last: nil, config: config)?.target == .chinese)
        #expect(follow(.simplified) == false && state.isOn)
    }

    @Test func taiwanExamplesUseTaiwansWords() {
        let all = Prompt.examples.flatMap { [$0.input] + $0.chinese } + RewriteStyle.catalog.flatMap(\.exampleRewrites)
            + Prompt.autocompleteChineseExamples.flatMap { [$0.context.before, $0.context.after, $0.answer] }
        let taiwan = all.map(OutputLanguage.traditionalTaiwan.written).joined(separator: "\n")
        for mainland in ["盡快", "用戶", "領導", "下周", "回趟家", "差點意思", "不好意思哈"] { #expect(!taiwan.contains(mainland), "\(mainland)") }
        for word in ["儘快", "使用者體驗", "主管", "下週"] { #expect(taiwan.contains(word), "\(word)") }
        #expect(Prompt.taiwan.keys.allSatisfy(all.contains), "each written for an example there is")
        #expect(Prompt.taiwan.values.allSatisfy { ChineseCharacters.writtenTraditional($0) != false }, "none of it Simplified")
        #expect(OutputLanguage.traditionalHongKong.written("你们团队得尽快修复") == "你們團隊得盡快修復")
        #expect(OutputLanguage.chinese.written("你们团队得尽快修复") == "你们团队得尽快修复")
        let typed = Prompt.autocompleteExamples(for: "感謝大家的支持，", chinese: .taiwan).map(\.answer)
        #expect(typed.contains("我們下週會公布最終結果。"), "\(typed)")
    }

    @Test func translateAsYouType() {
        let hant = OutputLanguage("zh-Hant")
        #expect(TranslateMode.first(of: [hant, .english], from: [.chinese], chinese: .taiwan) == .english)
        #expect(TranslateMode.first(of: [hant, .english], from: [.chinese]) == hant)
        #expect(TranslateMode.target(last: nil, outputs: [hant, .english], inputs: [.chinese], chinese: .hongkong) == .english)
        let chip = TranslateMode.Chip(source: .chinese, target: .english, chinese: .taiwan)
        #expect(chip.sourceText == "繁" && chip.text == "繁 → 英" && chip.sourceTag == "ZH-HANT")
        #expect(TranslateMode.Chip(source: .chinese, target: .english).sourceText == "中")
        #expect(TranslateMode.Chip(source: .chinese, target: .english, chinese: .hongkong).sourceTag == "ZH-HANT")
        let plan = TranslateMode.plan(for: "這個", target: .english, config: config(.taiwan))
        #expect(plan.input == .traditionalTaiwan)
        var state = TranslateMode.State(), typed = config(.taiwan, outputs: [hant, .english])
        typed.inputLanguages = [.chinese]
        #expect(state.enter(last: nil, config: typed)?.target == .english)
    }

    @Test func theComposersModeKnowsTheCharacters() {
        let composer = Composer(engine: nil)
        composer.inputLanguages = [.chinese]
        composer.chineseCharacters = .taiwan
        _ = composer.setTranslateMode(TranslateMode.Session(target: OutputLanguage("zh-Hant")))
        #expect(composer.translateModeChip()?.sourceText == "繁")
        #expect(!composer.modeCollects)
        composer.chineseCharacters = .simplified
        #expect(composer.translateModeChip()?.sourceText == "中")
    }

    @Test func autocompleteExamples() {
        let traditional = Prompt.autocompleteExamples(for: "這週五晚上", chinese: .taiwan)
        #expect(traditional.first?.context.before == "這週五晚上我們" && traditional.first?.answer == "一起去吃火鍋吧？")
        #expect(traditional.contains { $0.context.after.contains("別忘了帶鑰匙") })
        #expect(Prompt.autocompleteExamples(for: "这周五晚上").first?.answer == "一起去吃火锅吧？")
        let request = Prompt.autocompleteRequest(.init(before: "這週五晚上"), app: nil, onDevice: true, chinese: .hongkong)
        #expect(request.messages.compactMap(\.content.first?.text).contains("一起去吃火鍋吧？"))
    }

    @Test func replyInTheUsersCharacters() {
        #expect(ReplyContext.name(ofCode: "zh-Hant", chinese: .simplified) == "Simplified Chinese")
        #expect(ReplyContext.name(ofCode: "zh-Hans", chinese: .taiwan) == "Traditional Chinese (Taiwan)")
        #expect(ReplyContext.name(ofCode: "zh", chinese: .hongkong) == "Traditional Chinese (Hong Kong)")
        #expect(ReplyContext.name(ofCode: "ja", chinese: .taiwan) == "Japanese")
    }

    @Test func screenTextReadsTraditionalFirst() {
        #expect(ScreenText.languages(config(.taiwan)).prefix(2) == ["zh-Hant", "zh-Hans"])
        #expect(ScreenText.languages(config(.hongkong)).first == "zh-Hant")
        #expect(ScreenText.languages(config(.simplified)).first == "zh-Hans")
        #expect(!ScreenText.languages(config(.taiwan)).contains("zh-Hant-TW"))
    }

    @Test func remindersInTraditionalCharacters() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 9, hour: 16))!
        let parser = ReminderParser(calendar: calendar) { _ in [] }
        let later = parser.parse("兩個小時以後提醒我開會", now: now)
        #expect(later.title == "開會" && later.hasTime && later.date == now.addingTimeInterval(2 * 3600), "\(later)")
        let simplified = parser.parse("两个小时以后提醒我开会", now: now)
        #expect(simplified.date == later.date && simplified.title == "开会")
        let friday = parser.parse("下個禮拜五下午三點交報告", now: now)
        #expect(friday.title == "交報告" && friday.hasTime && friday.due == parser.parse("下个礼拜五下午三点交报告", now: now).due, "\(friday)")
        #expect(friday.due?.day == 16 && friday.due?.hour == 15, "\(friday)")
        #expect(ReminderParser.Written("這個禮拜五").text == "这个礼拜五")
    }

    @Test func theDoctorNamesTheOpenCCData() {
        let lines = [
            #"E20261102 10:00:00.000 1234 simplifier.cc:46] opencc config not found: "/Users/alice/Library/Application Support/AllInOneIME/Rime/opencc/s2twp.json""#,
            #"E20261102 10:05:00.000 1234 simplifier.cc:46] opencc config not found: "/Users/alice/Library/Application Support/AllInOneIME/Rime/opencc/s2hk.json""#,
        ]
        let summary = Doctor.summarizeLogLines(lines, home: "/Users/alice")
        #expect(summary == [Doctor.failedOpenCC + ", 2 times"] && !summary.joined().contains("alice"), "\(summary)")
        #expect(Doctor.summarizeLogLines(["E20261102 10:00:01.000 1234 simplifier.cc:93] Error initializing opencc: s2hk.json"])
                    == [Doctor.failedOpenCC])
        #expect(summary.allSatisfy { $0.count <= 120 })
        let english = Doctor.localizedLogEvent(summary[0], Doctor.Words(language: "en"))
        #expect(english.contains("missing or can't be read") && english.contains("reinstall AllInOneIME")
                    && english.contains("files of your own") && english.contains("Settings → Common → Characters"), "\(english)")
        let chinese = Doctor.localizedLogEvent(summary[0], Doctor.Words(language: "zh-Hans"))
        #expect(chinese.hasPrefix("Rime：繁体字的转换数据（OpenCC）缺少或读不出来") && chinese.contains("重新安装")
                    && chinese.hasSuffix("，2 次"), "\(chinese)")
    }

    @Test func earlierOpenCCErrorsAreResolvedAsTheLunarDatabasesAre() throws {
        let line = #"E20261102 10:00:00.000 1234 simplifier.cc:46] opencc config not found: "/Users/alice/Rime/opencc/s2twp.json""#
        func finding(_ openCC: Doctor.OpenCCNow) -> Doctor.Finding? {
            var facts = Doctor.Facts()
            facts.recentErrors = Doctor.summarizeLogLines([line], home: "/Users/alice", openCC: openCC)
            return Doctor.findings(facts, chinese: false).first { $0.area == .recentErrors }
        }
        #expect(finding(.unknown)?.status == .warning && finding(.unknown)?.title == "1 recent error in the logs")
        let logged = try #require(Doctor.glogTime(line))
        let copied = Doctor.OpenCCNow.provided(since: logged.addingTimeInterval(60))
        for (openCC, why) in [(copied, "this version provides it"), (.unused, "Simplified is chosen now")] {
            let found = finding(openCC)
            #expect(found?.status == .ok && found?.title == "An earlier Rime error is resolved", "\(openCC): \(String(describing: found))")
            #expect(found?.detail?.hasSuffix(why) == true, "\(String(describing: found?.detail))")
        }
        for since in [logged.addingTimeInterval(-60), logged] {
            #expect(finding(.provided(since: since))?.status == .warning, "copied \(since), logged \(logged)")
        }
        let chinese = Doctor.localizedLogEvent(Doctor.unusedOpenCC, Doctor.Words(language: "zh-Hans"))
        #expect(chinese == "之前运行 Rime 时用不了繁体字的转换数据（OpenCC）；现在选的是简体")
    }

    @Test func theTimeOfALibrimeLine() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let at = Doctor.glogTime("E20261102 10:00:00.250000 1234 simplifier.cc:46] opencc config not found", timeZone: tokyo)
        #expect(at == Date(timeIntervalSince1970: 1_793_581_200.25), "\(String(describing: at?.timeIntervalSince1970))")
        #expect(Doctor.glogTime("W20261102 10:00:01 1 x.cc:1] y", timeZone: tokyo) == Date(timeIntervalSince1970: 1_793_581_201))
        #expect(Doctor.glogTime("opencc config not found") == nil && Doctor.glogTime("E1102 10:00:00.0 1 x.cc:1] y") == nil)
    }

    @Test func theOpenCCDataOfEachCharacters() {
        #expect(ChineseCharacters.simplified.openCCData.isEmpty)
        #expect(ChineseCharacters.taiwan.openCCData.first == "s2twp.json" && ChineseCharacters.hongkong.openCCData.first == "s2hk.json")
        #expect(!ChineseCharacters.taiwan.openCCData.contains("HKVariants.ocd2") && !ChineseCharacters.hongkong.openCCData.contains("TWPhrases.ocd2"))
        #expect(ChineseCharacters.allCases.allSatisfy { $0.openCCData.allSatisfy(ChineseCharacters.openCCFiles.contains) })
    }
}

private extension Result {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
