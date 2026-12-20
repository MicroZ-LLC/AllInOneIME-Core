import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct QuickSchemeTests {

    @Test func quickTypesCodesAsWubiDoes() {
        #expect(PinyinScheme.allCases.filter(\.typesCodes) == [.wubi, .quick], "letters, not syllables: Wubi's and Quick's")
        #expect(!PinyinScheme.quick.isPinyin && !PinyinScheme.quick.isShuangpin && PinyinScheme.quick.algebra.isEmpty)
        #expect(PinyinScheme.allCases.last == .quick && PinyinScheme.others.last == .quick)
        #expect(PinyinScheme.quickData == ["quick5.schema.yaml", "quick5.dict.yaml", "quick5.supplement.dict.yaml",
                                           "cangjie5.base.dict.yaml"])
        #expect(PinyinScheme.zhuyinData.contains("essay.txt") && !PinyinScheme.quickData.contains("essay.txt"))
    }

    private static let quick5 = """
        schema:
          schema_id: quick5
          dependencies:
            - luna_quanpin
        switches:
          - name: ascii_mode
            reset: 0
          - name: full_shape
          - name: simplification
            states: [ 漢字, 汉字 ]
          - name: ascii_punct
        engine:
          filters:
            - simplifier
            - uniquifier
        speller:
          delimiter: " ;'"
        translator:
          dictionary: quick5
          preedit_format:
            - "xlit|abcdefghijklmnopqrstuvwxyz;'|日月金木水火土竹戈十大中一弓人心手口尸廿山女田難卜符··|"
        abc_segmentor:
          extra_tags:
            - reverse_lookup
        reverse_lookup:
          dictionary: luna_pinyin
          prism: luna_quanpin
          prefix: "`"
        punctuator:
          import_preset: default

        """

    private func folders() throws -> (shared: URL, user: URL) {
        let root = TestScratch.temporary("quick-scheme-\(UUID().uuidString)")
        let shared = root.appendingPathComponent("shared"), user = root.appendingPathComponent("user")
        try FileManager.default.createDirectory(at: shared.appendingPathComponent("lua"), withIntermediateDirectories: true)
        try Data("-- filter".utf8).write(to: shared.appendingPathComponent("lua/\(RemovedCandidates.luaFilter).lua"))
        let ice = "schema:\n  schema_id: rime_ice\nswitches:\n  - name: ascii_mode\n  - name: traditionalization\n"
            + "speller:\n  algebra:\n    - erase/^hm$/\n"
        try Data(ice.utf8).write(to: shared.appendingPathComponent("rime_ice.schema.yaml"))
        try Data(Self.quick5.utf8).write(to: shared.appendingPathComponent("quick5.schema.yaml"))
        return (shared, user)
    }

    @Test func itsPatchIsItsOwnWithItsKeysAndLineAsWubis() throws {
        let (shared, user) = try folders()
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let schema = shared.appendingPathComponent("rime_ice.schema.yaml")
        let patch = user.appendingPathComponent("quick5.custom.yaml")
        #expect(try FuzzyPinyin.apply(["f-h"], characters: .simplified, scheme: .quick, shapeCode: .moqi, schema: schema,
                                      userDir: user) == .written)
        let text = try String(contentsOf: patch, encoding: .utf8)
        #expect(text.hasPrefix(FuzzyPinyin.marker + "\n"))
        for line in ["  reverse_lookup/dictionary: rime_ice\n", "  reverse_lookup/prism: rime_ice\n",
                     "  abc_segmentor/extra_tags: []\n", "  translator/preedit_format: []\n",
                     "  speller/delimiter: \" '\"\n", "  speller/auto_select: false\n",
                     "  ascii_composer/switch_key: { Caps_Lock: clear, Shift_L: commit_text, Shift_R: commit_text, Control_L: noop, Control_R: noop }\n",
                     "  switches/@2/reset: 1\n", "  simplifier/opencc_config: t2s.json\n"] {
            #expect(text.contains(line), "\(line) in \(text)")
        }
        #expect(text.hasSuffix("  engine/filters/+:\n    - lua_filter@*\(RemovedCandidates.luaFilter)\n"))
        #expect(!text.contains("derive/") && !text.contains(ShapeCode.luaFilter) && !text.contains("「"))
        #expect(!text.contains("punctuator/import_preset") && !text.contains("traditionalize"))
        #expect(try FuzzyPinyin.apply(["f-h"], characters: .simplified, scheme: .quick, shapeCode: .moqi, schema: schema,
                                      userDir: user) == .unchanged)
        #expect(try FuzzyPinyin.apply([], characters: .hongkong, scheme: .quick, schema: schema, userDir: user) == .written)
        #expect(try String(contentsOf: patch, encoding: .utf8).contains("simplifier/opencc_config: t2hk.json"))
    }

    @Test func itsPatchGoesWithAnotherWayAndNeedsItsSchema() throws {
        let (shared, user) = try folders()
        defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
        let schema = shared.appendingPathComponent("rime_ice.schema.yaml")
        let patch = user.appendingPathComponent("quick5.custom.yaml")
        #expect(try FuzzyPinyin.apply([], characters: .hongkong, scheme: .quick, schema: schema, userDir: user) == .written)
        #expect(try FuzzyPinyin.apply([], characters: .hongkong, scheme: .wubi, schema: schema, userDir: user) == .written)
        #expect(!FileManager.default.fileExists(atPath: patch.path))
        try FileManager.default.removeItem(at: shared.appendingPathComponent("quick5.schema.yaml"))
        _ = try FuzzyPinyin.apply([], characters: .hongkong, scheme: .quick, schema: schema, userDir: user)
        #expect(!FileManager.default.fileExists(atPath: patch.path))
        #expect(PinyinScheme.quick.ownPatch(characters: .hongkong, schemaText: "") == nil)
    }

    @Test func eachSchemaGetsItsOwnKindOfCharactersPatch() throws {
        let ice = "switches:\n  - name: ascii_mode\n  - name: traditionalization\n"
        let zhuyin = "switches:\n  - name: ascii_mode\n  - options: [ zh_hant, zh_hans, zh_hant_hk, zh_hant_tw ]\n"
        for characters in ChineseCharacters.allCases {
            let quick = try #require(characters.patch(schema: Self.quick5), "\(characters)")
            #expect(quick.contains("  switches/@2/reset: 1\n"), "\(characters): \(quick)")
            #expect(quick.contains("  simplifier/opencc_config: \(characters.fromTraditional.openCC)\n"), "\(characters): \(quick)")
            #expect(quick.contains("「") == characters.isTraditional, "\(characters): \(quick)")
            #expect(!quick.contains("traditionalize") && !quick.contains("zh_hant"), "\(characters): \(quick)")
            let other = characters.patch(schema: zhuyin)
            #expect(other?.contains("\(characters.fromTraditional.option)/opencc_config") == true, "\(characters): \(String(describing: other))")
            #expect(other?.contains("simplifier/") == false)
            #expect((characters.patch(schema: ice)?.contains("traditionalize/opencc_config") ?? false) == characters.isTraditional)
        }
        #expect(ChineseCharacters.hongkong.patch(schema: "switches:\n  - name: ascii_mode\n") == nil)
    }

    @Test func pickingItChoosesHongKongsOnlyWhereNoneWereChosen() throws {
        let folder = TestScratch.temporary("quick-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = SettingsStore(configURL: folder.appendingPathComponent("config.json"))
        store.setPinyinScheme(.quick)
        #expect(store.config.pinyinScheme == "quick5" && store.config.chineseCharacters == .hongkong)
        store.setPinyinScheme(.zhuyin)
        #expect(store.config.chineseCharacters == .hongkong)
        store.setChineseCharacters(.simplified)
        store.setPinyinScheme(.quick)
        #expect(store.config.chineseCharacters == .simplified)
        let other = SettingsStore(configURL: folder.appendingPathComponent("other.json"))
        other.setPinyinScheme(.zhuyin)
        other.setPinyinScheme(.quick)
        #expect(other.config.chineseCharacters == .taiwan)
    }

    @Test func itsLineIsTheEnginesOwnAndItsCaretMovesALetter() {
        let engine = CaretEngine("ofhi", ends: [2, 4])
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.pinyinScheme = .quick
        composer.horizontalCandidates = true
        composer.refreshEngineState()
        #expect(composer.pinyinWhole == nil && composer.markedText == "of hi" && composer.markedCursor == 5)
        _ = composer.handleKeyDown(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
        #expect(engine.caret == 3 && engine.keys.allSatisfy { $0.mask == 0 }, "← a letter back, not a part: \(engine.keys)")
        _ = composer.placeCaret(atIndex: 1)
        #expect(engine.caret == 1 && composer.engineState.highlighted == 0)
    }
}
