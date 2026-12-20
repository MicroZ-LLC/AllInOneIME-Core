import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("Typing picker split", .serialized)
struct TypingPickerTests {
    static let shuangpinSchemes: [PinyinScheme] = [.xiaohe, .ziranma, .microsoft, .sogou, .zhinengABC, .pinyinJiajia, .ziguang]

    static let savedValues: [(scheme: PinyinScheme, value: String?)] = [
        (.full, nil), (.xiaohe, "double_pinyin_flypy"), (.ziranma, "double_pinyin"), (.microsoft, "double_pinyin_mspy"),
        (.sogou, "double_pinyin_sogou"), (.zhinengABC, "double_pinyin_abc"), (.pinyinJiajia, "double_pinyin_jiajia"),
        (.ziguang, "double_pinyin_ziguang"), (.zhuyin, "bopomofo"), (.wubi, "wubi86"), (.quick, "quick5"),
    ]

    private func configFile(scheme: String? = nil, characters: String? = nil) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("typing-picker-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        var json: [String: Any] = ["inputLanguages": ["zh", "en"], "uiLanguage": "en"]
        if let scheme { json["pinyinScheme"] = scheme }
        if let characters { json["chineseCharacters"] = characters }
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        return url
    }

    private func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func fileKeys(_ url: URL) throws -> Set<String> {
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return Set(object.keys)
    }

    private func isSendable<T: Sendable>(_: T.Type) -> Bool { true }

    @Test func theWaysInTheSpecsOrder() {
        #expect(TypingWay.allCases == [.fullPinyin, .shuangpin, .zhuyin, .wubi, .quick])
        #expect(TypingWay.allCases.map(\.rawValue) == ["fullPinyin", "shuangpin", "zhuyin", "wubi", "quick"])
        #expect(TypingWay(rawValue: "shuangpin") == .shuangpin)
        #expect(TypingWay(rawValue: "quick") == .quick)
        for (_, value) in Self.savedValues {
            if let value { #expect(TypingWay(rawValue: value) == nil, "\(value)") }
        }
        #expect(isSendable(TypingWay.self))
    }

    @Test func eachWayIsNamedInChineseAndEnglish() throws {
        let names: [TypingWay: (zh: String, en: String)] = [
            .fullPinyin: ("全拼", "Full pinyin"), .shuangpin: ("双拼", "Shuangpin"), .zhuyin: ("注音", "Zhuyin"),
            .wubi: ("五笔 86", "Wubi 86"), .quick: ("速成", "Quick (Sucheng)"),
        ]
        for way in TypingWay.allCases {
            let name = try #require(names[way], "\(way)")
            #expect(way.name(in: "zh-Hans") == name.zh, "\(way) in Chinese: \(way.name(in: "zh-Hans"))")
            #expect(way.name(in: "en") == name.en, "\(way) in English: \(way.name(in: "en"))")
        }
    }

    @Test func eachWaysNameIsInEveryLanguageOfTheCatalog() throws {
        let catalog = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Localizable.xcstrings")
        let tables = try StringCatalog.tables(from: Data(contentsOf: catalog))
        let languages = tables.filter { $0.value["Full pinyin"]?.isEmpty == false }.map(\.key).sorted()
        #expect(!languages.isEmpty)
        for language in languages {
            for way in TypingWay.allCases {
                let english = way.name(in: "en")
                #expect(tables[language]?[english]?.isEmpty == false, "\(language): \(english)")
            }
        }
    }

    @Test func everySchemeBelongsToItsWay() {
        #expect(TypingWay(PinyinScheme.full) == .fullPinyin)
        for scheme in Self.shuangpinSchemes {
            #expect(TypingWay(scheme) == .shuangpin, "\(scheme)")
        }
        #expect(TypingWay(PinyinScheme.zhuyin) == .zhuyin)
        #expect(TypingWay(PinyinScheme.wubi) == .wubi)
        #expect(TypingWay(PinyinScheme.quick) == .quick)
        for scheme in PinyinScheme.allCases {
            #expect((TypingWay(scheme) == .shuangpin) == scheme.isShuangpin, "\(scheme)")
        }
        #expect(Set(PinyinScheme.allCases.map { TypingWay($0) }) == Set(TypingWay.allCases))
        #expect(PinyinScheme.shuangpin == Self.shuangpinSchemes)
    }

    @Test func theSavedValuesAreThoseOfBefore() throws {
        #expect(PinyinScheme.allCases.count == Self.savedValues.count)
        for (scheme, value) in Self.savedValues {
            #expect(scheme.setting == value, "\(scheme)")
            #expect(PinyinScheme(setting: value) == scheme, "\(value ?? "nil")")
            var config = Config.default
            config.pinyinScheme = value
            let loaded = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
            #expect(loaded.pinyinScheme == value, "\(scheme)")
            #expect(loaded.typedPinyin == scheme, "\(scheme)")
        }
        #expect(PinyinScheme(setting: "full") == .full)
    }

    @Test func shuangpinChosenFirstIsXiaohe() throws {
        let url = try configFile()
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        #expect(store.typingWay == .fullPinyin)
        #expect(store.shuangpinScheme == .xiaohe)
        store.setTypingWay(.shuangpin)
        #expect(store.typingWay == .shuangpin)
        #expect(store.config.pinyinScheme == "double_pinyin_flypy")
        #expect(try Config.load(from: url).pinyinScheme == "double_pinyin_flypy")
        #expect(store.shuangpinScheme == .xiaohe)
    }

    @Test func eachWayChosenSavesItsSchemesValue() throws {
        let url = try configFile()
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        let steps: [(way: TypingWay, value: String?)] = [
            (.wubi, "wubi86"), (.zhuyin, "bopomofo"), (.shuangpin, "double_pinyin_flypy"), (.fullPinyin, nil),
            (.zhuyin, "bopomofo"), (.fullPinyin, nil), (.wubi, "wubi86"), (.shuangpin, "double_pinyin_flypy"),
            (.quick, "quick5"), (.wubi, "wubi86"), (.quick, "quick5"), (.shuangpin, "double_pinyin_flypy"), (.quick, "quick5"),
            (.fullPinyin, nil),
        ]
        for (way, value) in steps {
            store.setTypingWay(way)
            #expect(store.typingWay == way)
            #expect(store.config.pinyinScheme == value, "\(way): \(store.config.pinyinScheme ?? "nil")")
            #expect(store.config.typedPinyin == PinyinScheme(setting: value), "\(way)")
            #expect(try Config.load(from: url).pinyinScheme == value, "\(way) saved")
        }
    }

    @Test func theShuangpinSchemeUsedLastComesBackAfterTheOtherWays() throws {
        let url = try configFile()
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        store.setTypingWay(.shuangpin)
        store.setPinyinScheme(.ziranma)
        #expect(store.shuangpinScheme == .ziranma)
        #expect(try Config.load(from: url).pinyinScheme == "double_pinyin")
        for way in [TypingWay.fullPinyin, .zhuyin, .wubi, .quick] {
            store.setTypingWay(way)
            #expect(store.typingWay == way)
            #expect(store.shuangpinScheme == .ziranma, "after \(way)")
            store.setTypingWay(.shuangpin)
            #expect(store.config.typedPinyin == .ziranma, "back from \(way)")
            #expect(try Config.load(from: url).pinyinScheme == "double_pinyin", "back from \(way)")
        }
        store.setPinyinScheme(.ziguang)
        store.setTypingWay(.quick)
        store.setTypingWay(.wubi)
        store.setTypingWay(.zhuyin)
        store.setTypingWay(.fullPinyin)
        #expect(store.shuangpinScheme == .ziguang)
        store.setTypingWay(.shuangpin)
        #expect(store.config.pinyinScheme == "double_pinyin_ziguang")
        store.setPinyinScheme(.wubi)
        store.setPinyinScheme(.quick)
        store.setPinyinScheme(.zhuyin)
        store.setPinyinScheme(.full)
        #expect(store.shuangpinScheme == .ziguang)
        #expect(store.typingWay == .fullPinyin)
    }

    @Test func everyShuangpinSchemePickedIsTheOneRemembered() throws {
        let url = try configFile()
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        for scheme in Self.shuangpinSchemes.reversed() {
            store.setPinyinScheme(scheme)
            #expect(store.typingWay == .shuangpin, "\(scheme)")
            #expect(store.shuangpinScheme == scheme)
            store.setTypingWay(.fullPinyin)
            #expect(store.shuangpinScheme == scheme, "\(scheme) after full pinyin")
            store.setTypingWay(.shuangpin)
            #expect(store.config.typedPinyin == scheme)
            #expect(try Config.load(from: url).pinyinScheme == scheme.rawValue, "\(scheme)")
        }
    }

    @Test(arguments: [PinyinScheme.xiaohe, .ziranma, .microsoft, .sogou, .zhinengABC, .pinyinJiajia, .ziguang])
    func aShuangpinSchemeSavedBeforeIsTheOneRemembered(_ scheme: PinyinScheme) throws {
        let url = try configFile(scheme: scheme.rawValue)
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        #expect(store.typingWay == .shuangpin)
        #expect(store.shuangpinScheme == scheme)
        for way in [TypingWay.zhuyin, .wubi, .quick, .fullPinyin] {
            store.setTypingWay(way)
            store.setTypingWay(.shuangpin)
            #expect(store.config.typedPinyin == scheme, "back from \(way)")
            #expect(try Config.load(from: url).pinyinScheme == scheme.rawValue, "back from \(way)")
        }
    }

    @Test func theOtherWaysSavedShowAsThemselvesAndShuangpinStartsAtXiaohe() throws {
        let saved: [(value: String?, way: TypingWay)] = [
            (nil, .fullPinyin), ("full", .fullPinyin), ("bopomofo", .zhuyin), ("wubi86", .wubi), ("wubi98", .fullPinyin),
            ("quick5", .quick),
        ]
        for (value, way) in saved {
            let url = try configFile(scheme: value)
            defer { remove(url) }
            let store = SettingsStore(configURL: url)
            #expect(store.typingWay == way, "\(value ?? "none") saved")
            #expect(store.shuangpinScheme == .xiaohe, "\(value ?? "none") saved")
            store.setTypingWay(.shuangpin)
            #expect(store.config.typedPinyin == .xiaohe, "\(value ?? "none") saved")
            #expect(try Config.load(from: url).pinyinScheme == "double_pinyin_flypy", "\(value ?? "none") saved")
        }
    }

    @Test func theWayShownFollowsTheConfig() throws {
        let url = try configFile()
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        for (scheme, value) in Self.savedValues {
            store.config.pinyinScheme = value
            #expect(store.typingWay == TypingWay(scheme), "\(scheme)")
        }
    }

    @Test func zhuyinChosenAsAWayPicksTaiwansCharactersAsBefore() throws {
        let url = try configFile()
        defer { remove(url) }
        SettingsStore(configURL: url).setTypingWay(.zhuyin)
        #expect(try Config.load(from: url).chineseCharacters == .taiwan)

        let picked = try configFile(characters: "hongkong")
        defer { remove(picked) }
        SettingsStore(configURL: picked).setTypingWay(.zhuyin)
        #expect(try Config.load(from: picked).chineseCharacters == .hongkong)

        let others = try configFile()
        defer { remove(others) }
        let store = SettingsStore(configURL: others)
        store.setTypingWay(.shuangpin)
        store.setTypingWay(.wubi)
        store.setTypingWay(.fullPinyin)
        #expect(try Config.load(from: others).chineseCharacters == nil)
    }

    @Test func aWayChosenWritesTheFileAsItsSchemeChosenDid() throws {
        let byWay = try configFile()
        let byScheme = try configFile()
        defer {
            remove(byWay)
            remove(byScheme)
        }
        let ways = SettingsStore(configURL: byWay)
        let schemes = SettingsStore(configURL: byScheme)
        let before = try fileKeys(byWay)
        ways.setPinyinScheme(.sogou)
        schemes.setPinyinScheme(.sogou)
        let steps: [(way: TypingWay, scheme: PinyinScheme)] = [
            (.fullPinyin, .full), (.wubi, .wubi), (.shuangpin, .sogou), (.zhuyin, .zhuyin), (.shuangpin, .sogou), (.fullPinyin, .full),
            (.quick, .quick), (.shuangpin, .sogou), (.quick, .quick), (.fullPinyin, .full),
        ]
        for (way, scheme) in steps {
            ways.setTypingWay(way)
            schemes.setPinyinScheme(scheme)
            #expect(ways.config == schemes.config, "\(way)")
            #expect(try fileKeys(byWay) == fileKeys(byScheme), "\(way)")
            #expect(try Config.load(from: byWay) == Config.load(from: byScheme), "\(way)")
        }
        let after = try fileKeys(byWay)
        #expect(after.subtracting(before).isSubset(of: ["pinyinScheme", "chineseCharacters"]), "\(after.subtracting(before))")
        let encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(ways.config)) as? [String: Any])
        let named = encoded.keys.filter { $0.lowercased().contains("shuangpin") || $0.lowercased().contains("typingway") }
        #expect(named.isEmpty, "\(named)")
    }

    @Test func theDocumentsSchemeFieldKeepsItsValuesForEveryWay() throws {
        let saved: [(value: String?, shown: String, way: TypingWay)] = [
            (nil, "full", .fullPinyin), ("double_pinyin_flypy", "double_pinyin_flypy", .shuangpin),
            ("double_pinyin", "double_pinyin", .shuangpin), ("double_pinyin_ziguang", "double_pinyin_ziguang", .shuangpin),
            ("bopomofo", "bopomofo", .zhuyin), ("wubi86", "wubi86", .wubi), ("quick5", "quick5", .quick),
        ]
        let everyScheme = Set(PinyinScheme.allCases.map { AIConfig.JSONValue.string($0.rawValue) })
        for (value, shown, way) in saved {
            let url = try configFile(scheme: value)
            defer { remove(url) }
            let store = SettingsStore(configURL: url)
            let library = PluginLibrary(directory: url.deletingLastPathComponent().appendingPathComponent("plugins"))
            let service = SettingsService(store: store, platform: .mac, library: library)
            let field = try #require(service.document().field("pinyinScheme"), "\(shown)")
            #expect(field.value == .string(shown), "\(shown): \(String(describing: field.value))")
            #expect(Set(field.choices?.map(\.value) ?? []) == everyScheme, "\(shown)")
            #expect(store.typingWay == way, "\(shown)")
        }

        let url = try configFile()
        defer { remove(url) }
        let store = SettingsStore(configURL: url)
        let library = PluginLibrary(directory: url.deletingLastPathComponent().appendingPathComponent("plugins"))
        let service = SettingsService(store: store, platform: .mac, library: library)
        _ = try service.set("pinyinScheme", to: .string("double_pinyin_sogou")).get()
        #expect(store.typingWay == .shuangpin)
        #expect(store.shuangpinScheme == .sogou)
        _ = try service.set("pinyinScheme", to: .string("wubi86")).get()
        #expect(store.typingWay == .wubi)
        #expect(service.document().field("pinyinScheme")?.value == .string("wubi86"))
        _ = try service.set("pinyinScheme", to: .string("quick5")).get()
        #expect(store.typingWay == .quick)
        #expect(store.shuangpinScheme == .sogou)
        #expect(service.document().field("pinyinScheme")?.value == .string("quick5"))
        store.setTypingWay(.shuangpin)
        #expect(try Config.load(from: url).pinyinScheme == "double_pinyin_sogou")
        #expect(service.document().field("pinyinScheme")?.value == .string("double_pinyin_sogou"))
    }
}
