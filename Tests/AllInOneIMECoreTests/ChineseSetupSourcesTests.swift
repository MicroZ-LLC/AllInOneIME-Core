import Testing
@testable import AllInOneIMECore

@Suite("Chinese sources as a Mac lists them")
struct ChineseSetupSourcesTests {
    private func propose(_ sources: [EnabledInputSource], _ system: String) -> ChineseSetup {
        ChineseSetup.propose(sources: sources, systemLanguages: [system], ours: "com.allinoneime.inputmethod.AllInOneIME")
    }

    private func mode(_ name: String, _ language: String = "zh-Hans") -> EnabledInputSource {
        EnabledInputSource(id: "com.apple.inputmethod.\(name)", mode: "com.apple.inputmethod.\(name)", languages: [language])
    }

    private func parent(_ name: String, _ language: String = "zh-Hans") -> EnabledInputSource {
        EnabledInputSource(id: "com.apple.inputmethod.\(name)", languages: [language])
    }

    private let full = ChineseTyping(scheme: .full, characters: .simplified)

    @Test func applesParentSourcesAndHandwritingCountForNothing() {
        let sources = [parent("SCIM"), parent("TCIM", "zh-Hant"), parent("TYIM", "zh-Hant"),
                       parent("ChineseHandwriting"), mode("SCIM.ITABC")]
        #expect(propose(sources, "en-US") == .chosen(full))
        #expect(propose([parent("ChineseHandwriting")], "en-US") == ChineseSetup.none)
    }

    @Test func doubaoIsFullPinyin() {
        let doubao = EnabledInputSource(id: "com.bytedance.inputmethod.doubaoime.pinyin", languages: ["zh-Hans"])
        #expect(propose([doubao], "en-US") == .chosen(full))
    }

    @Test(arguments: ["en-US", "zh-Hant-TW"])
    func zhuyinEtenAsks(_ system: String) throws {
        let setup = propose([mode("TCIM.ZhuyinEten", "zh-Hant")], system)
        guard case let .ask(choices) = setup else {
            Issue.record("Eten is not our layout: \(setup)")
            return
        }
        #expect(choices.map(\.way) == TypingWay.allCases)
    }

    @Test func plainZhuyinIsStillChosen() {
        #expect(propose([mode("TCIM.Zhuyin", "zh-Hant")], "en-US")
            == .chosen(ChineseTyping(scheme: .zhuyin, characters: .taiwan)))
    }

    @Test func twoChoicesOfOneNameAreToldApartByTheirCharacters() throws {
        let setup = propose([mode("SCIM.ITABC"), mode("TCIM.Pinyin", "zh-Hant")], "en-US")
        let line = try #require(ChineseStartLine.make(setup, pack: .missing, language: "en"))
        #expect(line.choiceTitles == ["Full pinyin · Simplified", "Full pinyin · Traditional (Taiwan)"])
    }
}
