import Foundation
import Testing
@testable import AllInOneIMECore

final class SentenceModelWorld {
    static let language = "wanxiang-lts-zh-hans"
    static let modelFile = "wanxiang-lts-zh-hans.gram"
    static let grammarLine = "  grammar/language: wanxiang-lts-zh-hans"
    static let modelBytes = Data(repeating: 7, count: 4096)

    let root: URL
    let store: LanguagePackStore
    let shared: URL
    let user: URL
    let sources: URL
    let schema: URL

    static let schemaText = """
    schema:
      schema_id: rime_ice
      name: Acceptance schema
    switches:
      - name: traditionalization
        states: [ 简, 繁 ]
    engine:
      filters:
        - simplifier@traditionalize
        - uniquifier
    traditionalize:
      opencc_config: s2t.json
      option_name: traditionalization
    speller:
      alphabet: abcdefghijklmnopqrstuvwxyz
      algebra:
        - derive/^([nl])ue$/$1ve/
        - derive/([aeiou])ng$/$1gn/
    translator:
      dictionary: rime_ice
      user_dict: rime_ice
    """

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("sentence-model-acceptance-\(UUID().uuidString)", isDirectory: true)
        store = LanguagePackStore(directory: root.appendingPathComponent("packs", isDirectory: true))
        shared = store.folder(.chinesePinyin)
        user = root.appendingPathComponent("Rime", isDirectory: true)
        sources = root.appendingPathComponent("sources", isDirectory: true)
        schema = shared.appendingPathComponent("rime_ice.schema.yaml")
        for folder in [shared, user, sources] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try write(Self.schemaText, "rime_ice.schema.yaml")
        for scheme in PinyinScheme.shuangpin.map(\.schema) + ["bopomofo", "wubi86", "quick5"] {
            try write(Self.schemaText.replacingOccurrences(of: "schema_id: rime_ice", with: "schema_id: \(scheme)"),
                      "\(scheme).schema.yaml")
        }
        try write("---\nname: rime_ice\nversion: \"1\"\nsort: by_weight\n...\n你好\tni hao\t1000\n", "rime_ice.dict.yaml")
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func write(_ text: String, _ name: String) throws {
        try text.write(to: shared.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    var model: URL { shared.appendingPathComponent(Self.modelFile) }

    func addRemovedFilter() throws {
        let lua = shared.appendingPathComponent("lua", isDirectory: true)
        try FileManager.default.createDirectory(at: lua, withIntermediateDirectories: true)
        try "return {}\n".write(to: lua.appendingPathComponent("\(RemovedCandidates.luaFilter).lua"), atomically: true, encoding: .utf8)
    }

    var packFolder: URL { store.folder(.chineseSentences) }

    var ownModel: URL { packFolder.appendingPathComponent(Self.modelFile) }

    var installRecord: URL { packFolder.appendingPathComponent("install.json") }

    var linkTarget: String? { try? FileManager.default.destinationOfSymbolicLink(atPath: model.path) }

    @discardableResult
    func install() throws -> LanguagePackRecord {
        let made = store.directory.appendingPathComponent(".zh-sentences.tmp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        try Self.modelBytes.write(to: made.appendingPathComponent(Self.modelFile))
        try Data("{\"id\":\"zh-sentences\",\"version\":\"1.0.0\"}".utf8).write(to: made.appendingPathComponent("pack.json"))
        try store.finish(.chineseSentences, temporary: made,
                         record: LanguagePackRecord(id: "zh-sentences", version: "1.0.0", source: .library))
        return try #require(store.installed(.chineseSentences))
    }

    func link() throws {
        let from = store.installed(.chineseSentences).map { _ in packFolder }
        try store.linkData(.chinesePinyin, from: from, names: [Self.modelFile])
    }

    func addModel() throws {
        try install()
        try link()
    }

    func removeModel() throws {
        try store.remove(.chineseSentences)
        try link()
    }

    func expectLeftOut() throws {
        #expect(!SentenceModel.isPresent(in: shared))
        #expect(SentenceModel.added(to: nil, sharedData: shared) == nil)
        #expect(SentenceModel.added(to: "x", sharedData: shared) == "x")
        #expect(store.installed(.chineseSentences) == nil)
        try link()
        #expect(linkTarget == nil)
        #expect(!FileManager.default.fileExists(atPath: model.path))
    }

    var patch: URL { user.appendingPathComponent(FuzzyPinyin.fileName) }

    func own(_ scheme: String) -> URL { user.appendingPathComponent("\(scheme).custom.yaml") }

    func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func apply(_ fuzzy: [String] = [], characters: ChineseCharacters = .simplified,
               scheme: PinyinScheme = .full) throws -> FuzzyPinyin.Outcome {
        try FuzzyPinyin.apply(fuzzy, characters: characters, scheme: scheme, schema: schema, userDir: user)
    }

    static func lines(_ text: String, keyed key: String) -> [String] {
        text.components(separatedBy: "\n").filter { $0.hasPrefix("  \(key):") }
    }

    static func keys(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
            .filter { $0.hasPrefix("  ") && !$0.hasPrefix("   ") && $0.contains(":") }
            .map { String($0.dropFirst(2).prefix { $0 != ":" }) }
    }

    static func expectGrammar(_ text: String, _ note: String = "") {
        #expect(text.components(separatedBy: "\n").contains(grammarLine), "\(note)\n\(text)")
        #expect(lines(text, keyed: "grammar/language").count == 1, "\(note)\n\(text)")
        #expect(lines(text, keyed: "translator/contextual_suggestions") == ["  translator/contextual_suggestions: false"], "\(note)\n\(text)")
        #expect(text.components(separatedBy: "\n").filter { $0 == "patch:" }.count == 1, "\(note)\n\(text)")
        let all = keys(text)
        #expect(Set(all).count == all.count, "a key twice \(note)\n\(text)")
    }
}

@Suite struct SentenceModelAcceptanceTests {
    private typealias World = SentenceModelWorld

    @Test func theNamesAreTheModels() {
        #expect(SentenceModel.language == World.language)
        #expect(SentenceModel.fileName == World.modelFile)
    }

    @Test func withoutTheModelThePatchIsLeftAsItIs() throws {
        let world = try World()
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) == nil)
        #expect(SentenceModel.added(to: "x", sharedData: world.shared) == "x")
        #expect(!SentenceModel.isPresent(in: world.shared))
    }

    @Test func otherFilesAreNotTheModel() throws {
        let world = try World()
        for name in [World.modelFile + ".download", World.modelFile + ".part", "wanxiang-lts-zh-hant.gram", "zh-hans.gram"] {
            try world.write("x", name)
        }
        try Data("x".utf8).write(to: world.user.appendingPathComponent(World.modelFile))
        #expect(!SentenceModel.isPresent(in: world.shared))
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) == nil)
        #expect(try world.apply() == .unchanged)
        #expect(!FileManager.default.fileExists(atPath: world.patch.path))
    }

    @Test func withTheModelThereIsAPatchWithTheGrammarLines() throws {
        let world = try World()
        try world.addModel()
        #expect(SentenceModel.isPresent(in: world.shared))
        let alone = try #require(SentenceModel.added(to: nil, sharedData: world.shared))
        #expect(alone.hasPrefix(FuzzyPinyin.marker))
        World.expectGrammar(alone)
        let existing = FuzzyPinyin.marker + "\npatch:\n  menu/page_size: 9\n"
        let added = try #require(SentenceModel.added(to: existing, sharedData: world.shared))
        #expect(added.hasPrefix(existing))
        #expect(added == existing + SentenceModel.patchLines)
        World.expectGrammar(added)
    }

    @Test func aLinkToTheModelCountsAndADeadLinkDoesNot() throws {
        let world = try World()
        try world.addModel()
        #expect(world.linkTarget == world.ownModel.path)
        #expect(SentenceModel.isPresent(in: world.shared))
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) != nil)
        try FileManager.default.removeItem(at: world.ownModel)
        #expect(world.linkTarget != nil)
        #expect(!SentenceModel.isPresent(in: world.shared))
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) == nil)
        #expect(SentenceModel.added(to: "x", sharedData: world.shared) == "x")
    }

    @Test(arguments: [0, 1, 2048, 4095, 4097, 8192])
    func aModelOfAnotherSizeThanInstalledIsLeftOut(size: Int) throws {
        let world = try World()
        try world.addModel()
        #expect(try world.apply(["z-zh"]) == .written)
        World.expectGrammar(try world.text(world.patch))
        try Data(repeating: 7, count: size).write(to: world.ownModel)
        #expect(world.linkTarget != nil)
        try world.expectLeftOut()
        #expect(try world.apply(["z-zh"]) == .written)
        #expect(try world.text(world.patch) == FuzzyPinyin.patch(["z-zh"], schema: World.schemaText))
        #expect(try world.apply() == .removed)
        #expect(!FileManager.default.fileExists(atPath: world.patch.path))
    }

    @Test(arguments: [0, 2048, 8192])
    func aModelDamagedBeforeItIsLinkedIsNotLinked(size: Int) throws {
        let world = try World()
        try world.install()
        try Data(repeating: 7, count: size).write(to: world.ownModel)
        try world.link()
        #expect(world.linkTarget == nil)
        try world.expectLeftOut()
        #expect(try world.apply() == .unchanged)
        #expect(!FileManager.default.fileExists(atPath: world.patch.path))
    }

    @Test func aModelOfTheInstalledSizeStillCounts() throws {
        let world = try World()
        try world.addModel()
        try Data(repeating: 9, count: World.modelBytes.count).write(to: world.ownModel)
        #expect(SentenceModel.isPresent(in: world.shared))
        #expect(world.store.installed(.chineseSentences) != nil)
    }

    @Test func withoutItsInstallRecordTheModelIsLeftOut() throws {
        let world = try World()
        try world.addModel()
        try FileManager.default.removeItem(at: world.installRecord)
        try world.expectLeftOut()
    }

    @Test func aRecordWithoutTheSizeIsAMissingRecord() throws {
        let world = try World()
        try FileManager.default.createDirectory(at: world.packFolder, withIntermediateDirectories: true)
        try World.modelBytes.write(to: world.ownModel)
        try Data("{\"id\":\"zh-sentences\",\"version\":\"1\"}".utf8).write(to: world.packFolder.appendingPathComponent("pack.json"))
        try Data("{\"id\":\"zh-sentences\",\"version\":\"1\",\"source\":\"library\"}".utf8).write(to: world.installRecord)
        try FileManager.default.createSymbolicLink(at: world.model, withDestinationURL: world.ownModel)
        try world.expectLeftOut()
    }

    @Test func aFileCopiedInByHandIsNotTheModel() throws {
        let world = try World()
        try World.modelBytes.write(to: world.model)
        #expect(!SentenceModel.isPresent(in: world.shared))
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) == nil)
    }

    @Test func aDamagedModelIsOfferedAgainAndInstallsAgain() throws {
        let world = try World()
        try world.addModel()
        try Data().write(to: world.ownModel)
        #expect(world.store.installed(.chineseSentences) == nil)
        try world.addModel()
        #expect(world.store.installed(.chineseSentences) != nil)
        #expect(try Data(contentsOf: world.ownModel) == World.modelBytes)
        #expect(SentenceModel.isPresent(in: world.shared))
    }

    @Test func thePatchIsWrittenKeptAndRemovedWithTheModel() throws {
        let world = try World()
        try world.addModel()
        #expect(try world.apply() == .written)
        World.expectGrammar(try world.text(world.patch))
        #expect(try world.apply() == .unchanged)
        try world.removeModel()
        #expect(try world.apply() == .removed)
        #expect(!FileManager.default.fileExists(atPath: world.patch.path))
    }

    @Test func fuzzyPinyinAndTheGrammarLinesAreBothThere() throws {
        let world = try World()
        #expect(try world.apply(["z-zh"]) == .written)
        let before = try world.text(world.patch)
        #expect(before == FuzzyPinyin.patch(["z-zh"], schema: World.schemaText))
        #expect(!before.contains("grammar") && !before.contains("contextual_suggestions"))
        try world.addModel()
        #expect(try world.apply(["z-zh"]) == .written)
        let both = try world.text(world.patch)
        #expect(both.contains("speller/algebra:") && both.contains("derive/^zh/z/"))
        World.expectGrammar(both)
        try world.removeModel()
        #expect(try world.apply(["z-zh"]) == .written)
        #expect(try world.text(world.patch) == before)
    }

    @Test func traditionalAndAPersonalDictionaryKeepTheirLines() throws {
        let world = try World()
        try world.addModel()
        let source = world.sources.appendingPathComponent("team.dict.yaml")
        try "---\nname: team\nversion: \"1\"\nsort: by_weight\n...\n团队\ttuan dui\t10\n".write(to: source, atomically: true, encoding: .utf8)
        let store = PersonalDictionaryStore(userDirectory: world.user, schema: world.schema)
        _ = try store.importDictionary(from: source, fuzzyPinyin: ["z-zh"], characters: .taiwan)
        var text = try world.text(world.patch)
        World.expectGrammar(text, "after the import")
        _ = try world.apply(["z-zh"], characters: .taiwan)
        text = try world.text(world.patch)
        World.expectGrammar(text, "after applying again")
        #expect(World.lines(text, keyed: "translator/dictionary").count == 1, "\(text)")
        #expect(World.lines(text, keyed: "translator/user_dict").count == 1, "\(text)")
        #expect(text.contains("speller/algebra:") && text.contains("traditionaliz"), "\(text)")
    }

    @Test func theFilterOfRemovedCandidatesStaysBesideTheGrammarLines() throws {
        let world = try World()
        try world.addModel()
        try world.addRemovedFilter()
        #expect(try world.apply() == .written)
        let text = try world.text(world.patch)
        World.expectGrammar(text)
        #expect(text.contains("lua_filter@*\(RemovedCandidates.luaFilter)"), "\(text)")
    }

    @Test func shuangpinHasTheGrammarLines() throws {
        let world = try World()
        try world.addModel()
        _ = try world.apply(scheme: .xiaohe)
        World.expectGrammar(try world.text(world.own("double_pinyin_flypy")))
    }

    @Test(arguments: [PinyinScheme.zhuyin, .wubi, .quick])
    func zhuyinWubiAndQuickHaveNone(scheme: PinyinScheme) throws {
        let world = try World()
        try world.addModel()
        try world.addRemovedFilter()
        _ = try world.apply(characters: .taiwan, scheme: scheme)
        let own = try world.text(world.own(scheme.schema))
        #expect(!own.contains("grammar") && !own.contains("contextual_suggestions") && !own.contains("max_homophones"), "\(own)")
        World.expectGrammar(try world.text(world.patch), "the full pinyin file beside \(scheme)")
    }

    @Test func theUsersOwnPatchIsNotTouched() throws {
        let world = try World()
        try world.addModel()
        let mine = "patch:\n  menu/page_size: 9\n"
        try mine.write(to: world.patch, atomically: true, encoding: .utf8)
        _ = try world.apply()
        _ = try world.apply(["z-zh"])
        #expect(try world.text(world.patch) == mine)
    }

    @Test func thePatchLinesAreInThePatchsForm() {
        let lines = SentenceModel.patchLines.components(separatedBy: "\n").filter { !$0.isEmpty }
        #expect(lines.contains(World.grammarLine))
        #expect(lines.contains("  translator/contextual_suggestions: false"))
        #expect(!lines.contains("  translator/contextual_suggestions: true"))
        for line in lines {
            #expect(line.hasPrefix("  ") && !line.hasPrefix("   ") && !line.contains("\t"), "\(line)")
            #expect(line.hasPrefix("  grammar/") || line.hasPrefix("  translator/"), "\(line)")
        }
        #expect(SentenceModel.patchLines.hasSuffix("\n"))
    }

    @Test func thePackIsItsOwnAndTheCatalogIsUnchanged() {
        let pack = LanguagePack.chineseSentences
        #expect(LanguagePack.catalog == [.chinesePinyin, .koreanHangul, .hindiPhonetic])
        #expect(LanguagePack.for(.chinese) == .chinesePinyin)
        #expect(!LanguagePack.catalog.contains(pack))
        #expect(pack.id == "zh-sentences")
        #expect(pack.language == .chinese)
        #expect(Set(pack.requiredFiles) == ["pack.json", World.modelFile])
        #expect(pack.name.en == "Sentence model" && pack.name.zh == "长句模型")
        Features.$sentenceModelInTests.withValue(true) {
            #expect(LanguagePack.downloadable.filter { $0.id == "zh-sentences" } == [pack])
            #expect(LanguagePack.downloadable == LanguagePack.catalog + [pack])
        }
        #expect(LanguagePack.chinesePinyin.addOns == [pack])
        #expect(LanguagePack.koreanHangul.addOns.isEmpty)
        #expect(LanguagePack.hindiPhonetic.addOns.isEmpty)
        #expect(pack.addOns.isEmpty)
        #expect(LanguagePack.chinesePinyin.requiredFiles == ["pack.json", "default.yaml", "rime_ice.schema.yaml", "build/rime_ice.table.bin"])
    }

    @Test func whileTheModelIsNotShippedThePublicLibrarysIdsAreTodays() {
        #expect(!Features.sentenceModel)
        #expect(LanguagePack.downloadable.map(\.id) == ["zh-pinyin", "ko-hangul", "hi-phonetic"])
        Features.$sentenceModelInTests.withValue(true) {
            #expect(LanguagePack.downloadable.map(\.id) == ["zh-pinyin", "ko-hangul", "hi-phonetic", "zh-sentences"])
        }
    }

    @Test func installedLinkedIntoTheChinesePackAndNotCountedInItsSize() throws {
        let world = try World()
        let store = world.store
        let chinese = world.shared
        #expect(store.installed(.chineseSentences) == nil)
        let record = try world.install()
        #expect(record.id == "zh-sentences" && record.version == "1.0.0" && record.source == .library)
        #expect(store.installed(.chineseSentences) == record)
        let own = world.ownModel
        try FileManager.default.removeItem(at: own)
        #expect(store.installed(.chineseSentences) == nil)
        try World.modelBytes.write(to: own)
        #expect(store.installed(.chineseSentences) == record)

        let before = store.size(.chinesePinyin)
        try store.linkData(.chinesePinyin, from: world.packFolder, names: [World.modelFile])
        #expect(SentenceModel.isPresent(in: chinese))
        #expect(store.size(.chinesePinyin) == before)
        try store.linkData(.chinesePinyin, from: nil, names: [World.modelFile])
        #expect(world.linkTarget == nil)
        #expect(!SentenceModel.isPresent(in: chinese))
        #expect(FileManager.default.fileExists(atPath: own.path))
    }

    @Test func theModelIsNotShipped() {
        #expect(!Features.sentenceModel)
        #expect(Features.$sentenceModelInTests.withValue(true) { Features.sentenceModel })
    }
}
