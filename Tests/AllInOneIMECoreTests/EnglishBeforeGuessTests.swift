import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct EnglishBeforeGuessTests {
    func make(removed: [String] = [], _ pages: [String: [String]]) -> Composer {
        let fake = FakeEngine()
        for (letters, page) in pages { fake.dictionary[letters] = page }
        let words = ["what", "what's", "test", "for", "women", "ta", "hao", "wo", "he", "she", "you", "can",
                     "the", "css", "wsm"]
        let engine = EnglishWordsEngine(base: fake, dictionary: EnglishDictionary(words), removedCandidates: removed)
        return Composer(engine: engine, actionKey: .enter)
    }

    func type(_ letters: String, _ composer: Composer) {
        for character in letters { _ = composer.handleKeyDown(KeyEvent(keyCode: 0, characters: String(character))) }
    }

    func shown(_ composer: Composer) -> [String] { composer.engineState.candidates.map(\.text) }

    func expectChineseFirst(_ letters: String, _ page: [String], removed: [String] = [], shows: [String]? = nil) {
        let composer = make(removed: removed, [letters: page])
        type(letters, composer)
        #expect(shown(composer) == shows ?? page, "\(letters)")
        #expect(commits(composer.handleKeyDown(spaceKey)) == Array(page.prefix(1)), "\(letters)")
    }

    @Test func aWordFurtherDownMovesBeforeAGuessFromInitials() {
        let composer = make(["what": ["我还爱他", "我很爱她", "what", "what's"]])
        type("what", composer)
        #expect(shown(composer) == ["what", "我还爱他", "我很爱她", "what's"])
        #expect(commits(composer.handleKeyDown(spaceKey)) == ["what"])
    }

    @Test func aWordNextAfterAGuessMovesInFront() {
        let composer = make(["for": ["非偶然", "for"]])
        type("for", composer)
        #expect(shown(composer) == ["for", "非偶然"])
        #expect(commits(composer.handleKeyDown(spaceKey)) == ["for"])
    }

    @Test func aWordThePageLacksIsPutBeforeAGuess() {
        let composer = make(["test": ["托尔斯泰", "特使团"]])
        type("test", composer)
        #expect(shown(composer) == ["test", "托尔斯泰", "特使团"])
        #expect(commits(composer.handleKeyDown(spaceKey)) == ["test"])
    }

    @Test func wholePinyinSyllablesStayChineseFirst() {
        let pages = ["women": "我们", "ta": "他", "hao": "好", "wo": "我", "he": "和", "she": "设", "you": "有", "can": "参"]
        for (letters, first) in pages {
            expectChineseFirst(letters, [first, letters])
        }
    }

    @Test func anOrdinaryShortFirstCandidateStays() {
        expectChineseFirst("the", ["他和", "她和"])
        expectChineseFirst("the", ["他和", "the"])
        expectChineseFirst("for", ["佛", "for"])
    }

    @Test func abbreviationsOfInitialsOnlyStayChineseFirst() {
        expectChineseFirst("css", ["长沙市", "css"])
        expectChineseFirst("wsm", ["为什么", "wsm"])
        expectChineseFirst("css", ["长沙市", "测试时"])
    }

    @Test func aRemovedWordIsNeverPutFirst() {
        expectChineseFirst("for", ["非偶然", "for"], removed: ["for"], shows: ["非偶然"])
        expectChineseFirst("test", ["托尔斯泰", "特使团"], removed: ["test"])
    }

    @Test func lettersNotInTheDictionaryStayChineseFirst() {
        expectChineseFirst("wbat", ["我不爱他", "我不爱她"])
    }
}
