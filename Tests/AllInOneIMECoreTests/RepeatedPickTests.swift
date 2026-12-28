@testable import AllInOneIMECore
import AllInOneIMETestSupport
import Testing

struct RepeatedPickTests {
    private var picks = RepeatedPick()

    @Test mutating func aPickDeletedAtOnceIsAMistake() {
        picks.picked("笑死我了")
        let kept = picks.deletingKeepsItLearned()
        #expect(!kept)
    }

    @Test mutating func theSamePickMadeAgainStaysLearned() {
        for expected in [false, true, true, true] {
            picks.picked("笑死我了")
            let kept = picks.deletingKeepsItLearned()
            #expect(kept == expected)
        }
    }

    @Test mutating func onlyTheFirstBackspaceAfterAPickIsAboutIt() {
        picks.picked("笑死我了")
        let first = picks.deletingKeepsItLearned(), second = picks.deletingKeepsItLearned()
        #expect(!first && !second)
        picks.picked("笑死我了")
        let again = picks.deletingKeepsItLearned(), after = picks.deletingKeepsItLearned()
        #expect(again && !after)
    }

    @Test mutating func anotherWordPickedMeanwhileMakesItAMistakeAgain() {
        picks.picked("销售网络")
        _ = picks.deletingKeepsItLearned()
        picks.picked("笑死我了")
        picks.picked("销售网络")
        let kept = picks.deletingKeepsItLearned()
        #expect(!kept)
    }

    @Test mutating func aBackspaceAfterMoreTypingIsNotAboutThePick() {
        picks.picked("笑死我了")
        picks.typedOn()
        _ = picks.deletingKeepsItLearned()
        picks.picked("笑死我了")
        let kept = picks.deletingKeepsItLearned()
        #expect(!kept, "it was never undone")
    }

    @Test mutating func aBackspaceTooLateForLibrimeToUndoIsNoMistake() {
        picks.picked("笑死我了", at: 100)
        let late = picks.deletingKeepsItLearned(at: 104)
        picks.picked("笑死我了", at: 110)
        let corrected = picks.deletingKeepsItLearned(at: 113)
        picks.picked("笑死我了", at: 120)
        let again = picks.deletingKeepsItLearned(at: 121)
        #expect(!late && !corrected && again)
    }

    @Test func aWordOfTheUsersOwnPickedIsToldToTheEngineBelow() throws {
        let base = FakeEngine()
        base.dictionary["zorblax"] = ["组织"]
        let words = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]), words: ["zorblax"])
        words.type("nihao")
        #expect(words.selectCandidate(onPage: 0) && words.takeCommit() == "你好" && base.otherWordsPicked == 0)
        words.type("zorblax")
        let own = try #require(words.snapshot().candidates.firstIndex { $0.text == "zorblax" })
        #expect(words.selectCandidate(onPage: own) && words.takeCommit() == "zorblax" && base.otherWordsPicked == 1)
    }

    @Test func aTextReplacementPickedIsToldToTheEngineBelow() throws {
        let base = FakeEngine()
        let words = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        let engine = TextReplacementsEngine(base: words, read: { ["omw": "on my way"] })
        engine.type("omw")
        let own = try #require(engine.snapshot().candidates.firstIndex { $0.text == "on my way" })
        #expect(engine.selectCandidate(onPage: own) && engine.takeCommit() == "on my way" && base.otherWordsPicked == 1)
    }
}
