import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TypingWayTests {
    func file(_ scheme: PinyinScheme? = nil) throws -> URL {
        let folder = TestScratch.temporary("typing-way-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        let setting = scheme?.setting.map { "\"pinyinScheme\": \"\($0)\", " } ?? ""
        try Data("{\(setting)\"inputLanguages\": [\"zh\", \"en\"]}".utf8).write(to: url)
        return url
    }

    func saved(_ url: URL) throws -> String? { try Config.load(from: url).pinyinScheme }

    @Test func eachSchemeTypesOneWay() {
        #expect(TypingWay.allCases == [.fullPinyin, .shuangpin, .zhuyin, .wubi, .quick])
        #expect(TypingWay(.full) == .fullPinyin && TypingWay(.zhuyin) == .zhuyin && TypingWay(.wubi) == .wubi)
        #expect(TypingWay(.quick) == .quick)
        #expect(PinyinScheme.shuangpin.allSatisfy { TypingWay($0) == .shuangpin })
        #expect(PinyinScheme.shuangpin.count == 7)
        for scheme in PinyinScheme.allCases {
            #expect(TypingWay(scheme).scheme(shuangpin: scheme.isShuangpin ? scheme : .xiaohe) == scheme)
        }
        #expect(TypingWay.shuangpin.scheme(shuangpin: .ziguang) == .ziguang)
    }

    @Test func theWaysNames() {
        #expect(TypingWay.allCases.map { $0.name(in: "zh-Hans") } == ["全拼", "双拼", "注音", "五笔 86", "速成"])
        #expect(TypingWay.allCases.map { $0.name(in: "zh") } == ["全拼", "双拼", "注音", "五笔 86", "速成"])
        #expect(TypingWay.allCases.map { $0.name(in: "en") } == ["Full pinyin", "Shuangpin", "Zhuyin", "Wubi 86", "Quick (Sucheng)"])
        #expect(PinyinScheme.xiaohe.name(in: "zh-Hans") == "双拼 – 小鹤")
    }

    @Test func translatedInEveryLanguage() throws {
        let data = try Data(contentsOf: PinyinSchemeTests.package.appendingPathComponent("Resources/Localizable.xcstrings"))
        let lookup = InterfaceText.tableLookup(try StringCatalog.tables(from: data))
        for language in StringCatalogCheck.languages {
            for way in TypingWay.allCases {
                #expect(lookup(way.name(in: "en"), language)?.isEmpty == false, "\(language): \(way)")
            }
        }
    }

    @Test func shuangpinPicksTheSchemeUsedLast() throws {
        let url = try file()
        let store = SettingsStore(configURL: url)
        #expect(store.typingWay == .fullPinyin && store.shuangpinScheme == .xiaohe)
        store.setTypingWay(.shuangpin)
        #expect(store.typingWay == .shuangpin)
        #expect(try saved(url) == "double_pinyin_flypy")
        store.setPinyinScheme(.sogou)
        #expect(store.shuangpinScheme == .sogou)
        #expect(try saved(url) == "double_pinyin_sogou")
        for way in [TypingWay.fullPinyin, .zhuyin, .wubi] {
            store.setTypingWay(way)
            #expect(store.typingWay == way && store.shuangpinScheme == .sogou)
            store.setTypingWay(.shuangpin)
            #expect(store.config.typedPinyin == .sogou)
            #expect(try saved(url) == "double_pinyin_sogou")
        }
        store.setTypingWay(.fullPinyin)
        #expect(try saved(url) == nil)
        store.setTypingWay(.wubi)
        #expect(try saved(url) == "wubi86")
        store.setTypingWay(.fullPinyin)
        #expect(SettingsStore(configURL: url).shuangpinScheme == .xiaohe)
    }

    @Test func theSchemeSavedIsRemembered() throws {
        let url = try file(.microsoft)
        let store = SettingsStore(configURL: url)
        #expect(store.typingWay == .shuangpin && store.shuangpinScheme == .microsoft)
        store.setTypingWay(.shuangpin)
        #expect(try saved(url) == "double_pinyin_mspy")
        store.setTypingWay(.zhuyin)
        #expect(try saved(url) == "bopomofo")
        #expect(store.shuangpinScheme == .microsoft)
        store.setTypingWay(.shuangpin)
        #expect(try saved(url) == "double_pinyin_mspy")
    }

    @Test func aSchemeLeftInTheFileIsRemembered() throws {
        let url = try file(.ziguang)
        let store = SettingsStore(configURL: url)
        try Data("{\"inputLanguages\": [\"zh\", \"en\"]}".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
        store.reloadIfChanged()
        #expect(store.typingWay == .fullPinyin && store.shuangpinScheme == .ziguang)
        store.setTypingWay(.shuangpin)
        #expect(try saved(url) == "double_pinyin_ziguang")
    }

    @Test func zhuyinAsAWayFollowsTheSchemesRules() throws {
        let url = try file()
        let store = SettingsStore(configURL: url)
        store.setTypingWay(.zhuyin)
        #expect(store.config.chineseCharacters == .taiwan)
        #expect(try saved(url) == "bopomofo")
    }
}

@Suite("Shuangpin scheme names")
struct ShuangpinNameTests {
    @Test("the second menu names the scheme alone")
    func shortNames() {
        #expect(PinyinScheme.shuangpin.map { $0.shuangpinName(in: "zh-Hans") }
            == ["小鹤", "自然码", "微软", "搜狗", "智能ABC", "拼音加加", "紫光"])
        #expect(PinyinScheme.xiaohe.shuangpinName(in: "en") == "Xiaohe")
        #expect(PinyinScheme.full.shuangpinName(in: "en") == "Full pinyin")
    }
}
