import Foundation
import Testing
@testable import AllInOneIMECore

private final class SentenceModelWorld {
    static let language = "wanxiang-lts-zh-hans"
    static let modelFile = "wanxiang-lts-zh-hans.gram"
    static let grammarLine = "  grammar/language: wanxiang-lts-zh-hans"

    let root: URL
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
        shared = root.appendingPathComponent("shared", isDirectory: true)
        user = root.appendingPathComponent("Rime", isDirectory: true)
        sources = root.appendingPathComponent("sources", isDirectory: true)
        schema = shared.appendingPathComponent("rime_ice.schema.yaml")
        for folder in [shared, user, sources] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try write(Self.schemaText, "rime_ice.schema.yaml")
        for scheme in ["double_pinyin_flypy", "bopomofo", "wubi86", "quick5"] {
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

    func addModel() throws { try Data("model".utf8).write(to: model) }

    func removeModel() throws { try FileManager.default.removeItem(at: model) }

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
        let real = world.sources.appendingPathComponent(World.modelFile)
        try Data("model".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: world.model, withDestinationURL: real)
        #expect(SentenceModel.isPresent(in: world.shared))
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) != nil)
        try FileManager.default.removeItem(at: real)
        #expect(!SentenceModel.isPresent(in: world.shared))
        #expect(SentenceModel.added(to: nil, sharedData: world.shared) == nil)
        #expect(SentenceModel.added(to: "x", sharedData: world.shared) == "x")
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
        #expect(LanguagePack.downloadable.filter { $0.id == "zh-sentences" } == [pack])
        #expect(LanguagePack.downloadable == LanguagePack.catalog + [pack])
        #expect(LanguagePack.chinesePinyin.addOns == [pack])
        #expect(LanguagePack.koreanHangul.addOns.isEmpty)
        #expect(LanguagePack.hindiPhonetic.addOns.isEmpty)
        #expect(pack.addOns.isEmpty)
        #expect(LanguagePack.chinesePinyin.requiredFiles == ["pack.json", "default.yaml", "rime_ice.schema.yaml", "build/rime_ice.table.bin"])
    }

    @Test func installedLinkedIntoTheChinesePackAndNotCountedInItsSize() throws {
        let world = try World()
        let store = LanguagePackStore(directory: world.root.appendingPathComponent("packs", isDirectory: true))
        let folder = store.directory.appendingPathComponent("zh-sentences", isDirectory: true)
        let chinese = store.folder(.chinesePinyin)
        for made in [folder, chinese] {
            try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        }
        try Data("{\"id\":\"zh-sentences\",\"version\":\"1\",\"source\":\"library\"}".utf8)
            .write(to: folder.appendingPathComponent("install.json"))
        try Data("{\"id\":\"zh-sentences\",\"version\":\"1\"}".utf8).write(to: folder.appendingPathComponent("pack.json"))
        #expect(store.installed(.chineseSentences) == nil)
        let own = folder.appendingPathComponent(World.modelFile)
        try Data(repeating: 7, count: 4096).write(to: own)
        #expect(store.installed(.chineseSentences) == LanguagePackRecord(id: "zh-sentences", version: "1", source: .library))

        let before = store.size(.chinesePinyin)
        try store.linkData(.chinesePinyin, from: folder, names: [World.modelFile])
        #expect(SentenceModel.isPresent(in: chinese))
        #expect(store.size(.chinesePinyin) == before)
        try store.linkData(.chinesePinyin, from: nil, names: [World.modelFile])
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: chinese.appendingPathComponent(World.modelFile).path)) == nil)
        #expect(!SentenceModel.isPresent(in: chinese))
        #expect(FileManager.default.fileExists(atPath: own.path))
    }

    @Test func theModelIsNotShipped() {
        #expect(!Features.sentenceModel)
        #expect(Features.$sentenceModelInTests.withValue(true) { Features.sentenceModel })
    }
}
