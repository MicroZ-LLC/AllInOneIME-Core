import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

extension LettersAsTypedTests {
    @Test func aChineseWordPickedIsFirstForLettersFromAnotherMacToo() async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.englishWords = ["wdnmd"]
            let host = host(config)
            #expect(offered("wdnmd", host).first == "wdnmd")
            pick(2, for: "wdnmd", host)
            #expect(offered("wdnmd", host) == ["我的你们的", "wdnmd", "我的"])
        }
    }

    @Test func aWordOfTheUsersOwnIsToldToTheEngineBelow() {
        let base = FakeEngine()
        base.dictionary = Self.pages
        let words = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]), words: ["wdnmd"])
        var picked: [[String]] = []
        words.candidatePicked = { picked.append([$0, $1]) }
        words.type("wdnmd")
        #expect(words.selectCandidate(onPage: 0) && words.takeCommit() == "wdnmd")
        #expect(base.otherWords == ["wdnmd"] && picked == [["wdnmd", "wdnmd"]], "\(base.otherWords) \(picked)")
        words.type("xswl")
        words.otherWordPicked("on my way")
        #expect(base.otherWords == ["wdnmd", "on my way"] && picked.last == ["on my way", "xswl"], "\(picked)")
    }
}
