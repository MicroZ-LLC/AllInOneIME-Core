import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let ours = "com.allinoneime.inputmethod.AllInOneIME"

private func apple(_ name: String) -> EnabledInputSource {
    let traditional = name.hasPrefix("TCIM") || name.hasPrefix("TYIM")
    let id = "com.apple.inputmethod.\(name)"
    return EnabledInputSource(id: id, mode: id, languages: [traditional ? "zh-Hant" : "zh-Hans"])
}

private func third(_ id: String) -> EnabledInputSource { EnabledInputSource(id: id, mode: id, languages: ["zh-Hans"]) }

private let abc = EnabledInputSource(id: "com.apple.keylayout.ABC", languages: ["en"])
private let pinyin = apple("SCIM.ITABC")
private let traditionalPinyin = apple("TCIM.Pinyin")
private let wubi = apple("SCIM.WBX")
private let cangjie = apple("TCIM.Cangjie")
private let sogou = third("com.sogou.inputmethod.sogou.pinyin")
private let squirrel = third("im.rime.inputmethod.Squirrel.Hans")
private let japanese = EnabledInputSource(id: "com.apple.inputmethod.Kotoeri.RomajiTyping",
                                          mode: "com.apple.inputmethod.Japanese", languages: ["ja"])

private func typing(_ scheme: PinyinScheme, _ characters: ChineseCharacters) -> ChineseTyping {
    ChineseTyping(scheme: scheme, characters: characters)
}

private func propose(_ sources: [EnabledInputSource], _ system: [String], shuangpin: PinyinScheme? = nil) -> ChineseSetup {
    ChineseSetup.propose(sources: sources, systemLanguages: system, shuangpin: shuangpin, ours: ours)
}

private func asked(_ setup: ChineseSetup) -> [ChineseTyping]? {
    if case let .ask(choices) = setup { choices } else { nil }
}

private func isFiveWays(_ setup: ChineseSetup) -> Bool {
    guard let choices = asked(setup) else { return false }
    return choices.count == 5 && Set(choices.map(\.scheme.isShuangpin)).count == 2
        && Set(choices.map { TypingWay($0.scheme) }) == Set(TypingWay.allCases)
}

struct ChineseSourceCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var sources: [EnabledInputSource]
    var system: [String]
    var expected: ChineseSetup

    init(_ name: String, _ sources: [EnabledInputSource], _ system: String, _ expected: ChineseSetup) {
        (testDescription, self.sources, self.system, self.expected) = (name, sources, [system], expected)
    }
}

@Suite("A fresh install adds Chinese")
struct ChineseSetupAcceptanceTests {
    static let chosen: [ChineseSourceCase] = [
        .init("Apple Pinyin", [abc, pinyin], "en-US", .chosen(typing(.full, .simplified))),
        .init("Apple Pinyin, Traditional, Taiwan", [abc, traditionalPinyin], "zh-Hant-TW", .chosen(typing(.full, .taiwan))),
        .init("Apple Pinyin, Traditional, Hong Kong", [abc, traditionalPinyin], "zh-Hant-HK", .chosen(typing(.full, .hongkong))),
        .init("Apple Zhuyin", [abc, apple("TCIM.Zhuyin")], "en-US", .chosen(typing(.zhuyin, .taiwan))),
        .init("Apple Zhuyin on a Hong Kong system", [apple("TCIM.Zhuyin")], "zh-Hant-HK", .chosen(typing(.zhuyin, .taiwan))),
        .init("Apple Wubi", [abc, wubi], "en-US", .chosen(typing(.wubi, .simplified))),
        .init("Apple Sucheng", [abc, apple("TCIM.Jianyi")], "zh-Hant-TW", .chosen(typing(.quick, .taiwan))),
        .init("Sogou", [abc, sogou], "en-US", .chosen(typing(.full, .simplified))),
        .init("WeType", [abc, third("com.tencent.inputmethod.wetype.pinyin")], "en-US", .chosen(typing(.full, .simplified))),
        .init("Baidu", [abc, third("com.baidu.inputmethod.BaiduIM.pinyin")], "en-US", .chosen(typing(.full, .simplified))),
        .init("iFlytek", [abc, third("com.iflytek.inputmethod.iFlytekIME.pinyin")], "ja-JP", .chosen(typing(.full, .simplified))),
        .init("third-party Wubi", [abc, third("com.sogou.inputmethod.sogouWB.wubi")], "en-US", .chosen(typing(.wubi, .simplified))),
        .init("Sogou and Apple Pinyin give one answer", [abc, sogou, pinyin], "en-US", .chosen(typing(.full, .simplified))),
        .init("IDs are matched without regard to case", [third("COM.APPLE.INPUTMETHOD.SCIM.ITABC")], "en-US",
              .chosen(typing(.full, .simplified))),
        .init("a Japanese method is not Chinese", [abc, japanese], "zh-Hans-CN", .chosen(typing(.full, .simplified))),
        .init("an enabled source comes before the system language", [abc, wubi], "zh-Hant-TW", .chosen(typing(.wubi, .simplified))),
    ]

    @Test(arguments: chosen)
    func anEnabledChineseSourceChooses(_ c: ChineseSourceCase) {
        #expect(propose(c.sources, c.system) == c.expected)
        #expect(propose(Array(c.sources.reversed()), c.system) == c.expected)
    }

    static let bySystem: [(String, ChineseSetup)] = [
        ("zh-Hans-CN", .chosen(typing(.full, .simplified))),
        ("zh-CN", .chosen(typing(.full, .simplified))),
        ("zh-Hans-SG", .chosen(typing(.full, .simplified))),
        ("zh-Hant-TW", .chosen(typing(.zhuyin, .taiwan))),
    ]

    @Test(arguments: bySystem)
    func withNoChineseSourceAChineseSystemChooses(_ system: String, _ expected: ChineseSetup) {
        #expect(propose([], [system]) == expected)
        #expect(propose([abc], [system, "en-US"]) == expected)
    }

    @Test(arguments: ["zh-Hant-HK", "zh-Hant-MO", "yue-Hant-HK"])
    func hongKongAndMacauAreAsked(_ system: String) {
        #expect(isFiveWays(propose([], [system])))
        #expect(isFiveWays(propose([abc], [system])))
    }

    static let notChinese: [[String]] = [["en-US", "zh-Hans-CN"], ["en-US", "zh-Hant-HK"], ["ja-JP"], ["ko-KR", "zh-CN"], []]

    @Test(arguments: notChinese)
    func nothingIsAddedForASystemThatIsNotChineseFirst(_ system: [String]) {
        #expect(propose([], system) == ChineseSetup.none)
        #expect(propose([abc, japanese], system) == ChineseSetup.none)
    }

    @Test(arguments: ["en-US", "zh-Hans-CN", "zh-Hant-TW", "zh-Hant-HK"])
    func cangjieStrokeAndCantoneseAloneAreNeverChosen(_ system: String) {
        let alone = [[cangjie], [apple("SCIM.WBH")], [apple("TCIM.WBH")], [apple("TYIM.Cangjie")], [apple("TYIM.Stroke")],
                     [apple("TYIM.Phonetic")], [cangjie, apple("TCIM.WBH")]]
        for sources in alone {
            let setup = propose([abc] + sources, [system])
            #expect(isFiveWays(setup), "\(sources.map(\.id)): \(setup)")
        }
    }

    @Test func theCantoneseSetsSuchengIsQuick() {
        guard case let .chosen(found) = propose([apple("TYIM.Sucheng")], ["zh-Hant-HK"]) else {
            Issue.record("not chosen")
            return
        }
        #expect(found.scheme == .quick && found.characters.isTraditional)
    }

    @Test func cangjieBesidePinyinAsksWithFullPinyinFirst() {
        for sources in [[cangjie, pinyin], [pinyin, cangjie]] {
            let setup = propose(sources, ["zh-Hans-CN"])
            #expect(isFiveWays(setup), "\(setup)")
            #expect(asked(setup)?.first?.scheme == .full)
        }
    }

    @Test(arguments: ["en-US", "zh-Hans-CN"])
    func anUnknownChineseSourceAsks(_ system: String) {
        #expect(isFiveWays(propose([abc, squirrel], [system])))
    }

    @Test func pinyinAndWubiAskWhichOfTheTwo() {
        let expected = ChineseSetup.ask([typing(.full, .simplified), typing(.wubi, .simplified)])
        #expect(propose([abc, pinyin, wubi], ["en-US"]) == expected)
        #expect(propose([wubi, pinyin, abc], ["zh-Hans-CN"]) == expected)
    }

    @Test(arguments: [PinyinScheme.xiaohe, .ziranma, .microsoft])
    func aShuangpinSchemeThatWasReadIsChosen(_ scheme: PinyinScheme) {
        #expect(propose([abc, apple("SCIM.Shuangpin")], ["en-US"], shuangpin: scheme) == .chosen(typing(scheme, .simplified)))
        #expect(propose([apple("TCIM.Shuangpin")], ["zh-Hant-TW"], shuangpin: scheme) == .chosen(typing(scheme, .taiwan)))
    }

    @Test func aShuangpinSchemeThatWasNotReadAsksForOneOfTheSeven() {
        let choices = asked(propose([abc, apple("SCIM.Shuangpin")], ["en-US"])) ?? []
        #expect(choices.count == 7 && Set(choices.map(\.scheme)) == Set(PinyinScheme.shuangpin))
        #expect(choices.allSatisfy { $0.characters == .simplified })
    }

    @Test func aReadShuangpinSchemeChangesNothingWithoutAShuangpinSource() {
        #expect(propose([abc, pinyin], ["en-US"], shuangpin: .xiaohe) == .chosen(typing(.full, .simplified)))
        #expect(propose([abc], ["zh-Hans-CN"], shuangpin: .xiaohe) == .chosen(typing(.full, .simplified)))
        #expect(propose([abc], ["en-US"], shuangpin: .xiaohe) == ChineseSetup.none)
    }

    @Test func ourOwnSourcesAreLeftOut() {
        let mine = [EnabledInputSource(id: ours, languages: ["zh-Hans", "en"]),
                    EnabledInputSource(id: ours + ".pinyin", mode: ours + ".pinyin", languages: ["zh-Hans"])]
        #expect(propose(mine, ["en-US"]) == ChineseSetup.none)
        #expect(propose(mine + [abc], ["zh-Hant-TW"]) == .chosen(typing(.zhuyin, .taiwan)))
        #expect(propose(mine + [wubi], ["en-US"]) == .chosen(typing(.wubi, .simplified)))
    }

    @Test func aFreshInstallOnAChineseMacTypesChineseFirst() throws {
        guard case let .chosen(found) = propose([abc, pinyin], ["en-US"]) else {
            Issue.record("nothing chosen for a Mac with Apple Pinyin on")
            return
        }
        var config = Config.fresh(preferring: ["en-US"])
        config.setChinese(found)
        #expect(config.inputLanguages == [.chinese, .english] && config.defaultInput == .chinese)
        let reread = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(reread.inputLanguages == [.chinese, .english] && reread.defaultInput == .chinese)
    }

    private func fields(_ config: Config) throws -> [String: NSObject] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: NSObject]
        return try #require(object)
    }

    @Test(arguments: [typing(.full, .simplified), typing(.xiaohe, .taiwan), typing(.zhuyin, .taiwan),
                      typing(.wubi, .simplified), typing(.quick, .hongkong)])
    func setChineseChangesOnlyTheTyping(_ chosen: ChineseTyping) throws {
        var before = Config.fresh(preferring: ["ja-JP"])
        before.provider = .anthropic
        before.uiLanguage = "en"
        var after = before
        after.setChinese(chosen)
        #expect(after.inputLanguages == [.chinese, .english] && after.defaultInput == .chinese)
        #expect(after.pinyinScheme == chosen.scheme.setting && after.chineseCharacters == chosen.characters)
        let (old, new) = (try fields(before), try fields(after))
        let changed = Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }
        #expect(changed.isSubset(of: ["inputLanguages", "defaultInput", "pinyinScheme", "chineseCharacters"]), "\(changed)")
        #expect(after.outputLanguages == before.outputLanguages && after.provider == .anthropic)
    }

    private func folder() throws -> URL {
        let url = TestScratch.temporary("chinese-setup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func onlyAStartedInstallWithNoSettingsAndNoRimeIsFresh() throws {
        let root = try folder()
        let file = root.appendingPathComponent("config.json"), rime = root.appendingPathComponent("Rime")
        #expect(ChineseSetup.isFresh(started: true, configFile: file, rimeUserFolder: rime))
        try FileManager.default.createDirectory(at: rime, withIntermediateDirectories: true)
        #expect(ChineseSetup.isFresh(started: true, configFile: file, rimeUserFolder: rime), "an empty folder was never deployed")
        #expect(!ChineseSetup.isFresh(started: false, configFile: file, rimeUserFolder: rime), "an update")
    }

    @Test(arguments: ["{}", #"{"inputLanguages": ["en"]}"#, "not json", ""])
    func anExistingSettingsFileIsNeverFresh(_ contents: String) throws {
        let root = try folder()
        let file = root.appendingPathComponent("config.json"), rime = root.appendingPathComponent("Rime")
        try Data(contents.utf8).write(to: file)
        #expect(!ChineseSetup.isFresh(started: true, configFile: file, rimeUserFolder: rime))
    }

    @Test(arguments: ["build", "installation.yaml"])
    func aDeployedRimeIsNotFresh(_ deployed: String) throws {
        let root = try folder()
        let file = root.appendingPathComponent("config.json"), rime = root.appendingPathComponent("Rime")
        try FileManager.default.createDirectory(at: rime.appendingPathComponent(deployed), withIntermediateDirectories: true)
        #expect(!ChineseSetup.isFresh(started: true, configFile: file, rimeUserFolder: rime))
    }

    @Test func theChosenWayHasItsName() {
        for scheme in [PinyinScheme.full, .zhuyin, .wubi, .quick] {
            let way = typing(scheme, .simplified)
            #expect(way.way == TypingWay(scheme))
            for language in ["zh-Hans", "en"] { #expect(way.name(in: language) == TypingWay(scheme).name(in: language)) }
        }
        #expect(typing(.xiaohe, .simplified).way == .shuangpin)
        for language in ["zh-Hans", "en"] {
            let names = PinyinScheme.shuangpin.map { typing($0, .simplified).name(in: language) }
            #expect(Set(names).count == 7 && !names.contains(""), "the seven choices must be told apart: \(names)")
        }
    }

    private func line(_ setup: ChineseSetup, _ pack: ChineseStartLine.Pack, _ language: String) -> ChineseStartLine? {
        ChineseStartLine.make(setup, pack: pack, language: language)
    }

    @Test(arguments: [("zh-Hans", "中文打法：全拼 · 正在下载 42%", "中文打法：全拼 ✓", "中文打法：全拼 · 下载失败，先用英文"),
                      ("en", "Chinese: Full pinyin · Downloading 42%", "Chinese: Full pinyin ✓",
                       "Chinese: Full pinyin · Download failed, English still works")])
    func theStartLineSaysHowThePackStands(_ language: String, _ downloading: String, _ ready: String, _ failed: String) {
        let setup = ChineseSetup.chosen(typing(.full, .simplified))
        let loading = line(setup, .downloading(0.42), language)
        #expect(loading?.text == downloading && loading?.action == .change && loading?.choices == [])
        let done = line(setup, .ready, language)
        #expect(done?.text == ready && done?.action == .change && done?.help == nil)
        let broken = line(setup, .failed("The network is offline"), language)
        #expect(broken?.text == failed && broken?.action == .retry && broken?.help == "The network is offline")
    }

    @Test(arguments: [ChineseStartLine.Pack.missing, .downloading(nil), .downloading(0), .downloading(0.999), .failed("x")])
    func noTickBeforeThePackIsReady(_ pack: ChineseStartLine.Pack) throws {
        let found = try #require(line(.chosen(typing(.full, .simplified)), pack, "en"))
        #expect(!found.text.isEmpty && !found.text.contains("✓"), "\(found.text)")
    }

    @Test(arguments: [("zh-Hans", "中文打法：选一种"), ("en", "How do you type Chinese?")])
    func askingOffersTheChoices(_ language: String, _ text: String) {
        let choices = [typing(.full, .simplified), typing(.wubi, .simplified)]
        let found = line(.ask(choices), .missing, language)
        #expect(found?.text == text && found?.choices == choices && found?.action == nil)
    }

    @Test func nothingProposedShowsNoLine() {
        for pack in [ChineseStartLine.Pack.missing, .downloading(0.5), .ready, .failed("x")] {
            #expect(line(.none, pack, "en") == nil)
        }
        #expect(line(.chosen(typing(.full, .simplified)), .ready, "en") != nil)
    }
}
