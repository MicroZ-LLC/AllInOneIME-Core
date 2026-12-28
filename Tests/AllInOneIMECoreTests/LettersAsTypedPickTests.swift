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

    @Test func aChineseWordPickedOverADictionaryWordIsFirstAfterEnglishToo() async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            let host = host(store: store)
            pick(1, for: "css", host)
            #expect(!store.keepsAnything && offered("css", host) == ["测试时", "粗俗说"], "never offered: nothing to put second")
            host.type("css")
            host.session.englishWords?.englishBefore = true
            host.press(k("2"))
            #expect(host.document == "测试时测试时" && store.asTyped("css")?.comeFirst == false, "\(host.document)")
            #expect(offered("css", host) == ["测试时", "css", "粗俗说"])
        }
    }

    @Test func aChineseWordPickedBeforeTheSettingsParseCounts() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            var valid = false
            let host = host(kept: kept, store: store, valid: { valid })
            putInAsTyped("xswl", host)
            pick(1, for: "xswl", host)
            putInAsTyped("xswl", host)
            #expect(!store.keepsAnything)
            valid = true
            host.focus()
            #expect(kept.words == ["xswl"] && store.asTyped("xswl")?.comeFirst == false, "\(kept.words)")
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
