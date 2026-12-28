import AllInOneIMECore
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
}
