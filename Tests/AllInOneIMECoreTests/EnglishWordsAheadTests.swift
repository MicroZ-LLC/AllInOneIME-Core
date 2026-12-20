import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EnglishWordsAheadTests {
    @Test func madeAheadForWhatTheyAreMadeOf() {
        var config = Config.default
        config.englishWords = ["Bedrock", "SageMaker"]
        let jargon = [JargonEntry(term: "north star", meaning: "the goal"), JargonEntry(term: "抓手")]
        EnglishWordsEngine.Words.prepare(config, jargon: jargon)
        let ahead = EnglishWordsEngine.Words.ahead(for: EnglishWordsEngine.Words.madeOf(config, jargon: jargon))
        #expect(ahead?.words == EnglishWords.offered(config, jargon: jargon))
        #expect(ahead?.keys.contains("northstar") == true && ahead?.keys.contains("bedrock") == true)
        var more = config
        more.englishWords.append("Kiro")
        #expect(EnglishWordsEngine.Words.ahead(for: EnglishWordsEngine.Words.madeOf(more, jargon: jargon)) == nil)
        #expect(EnglishWordsEngine.Words.ahead(for: EnglishWordsEngine.Words.madeOf(config, jargon: [])) == nil)
    }

    @Test func theEngineOffersThemAsGiven() {
        let words = ["Bedrock", "bedrock", "SageMaker"]
        let engine = EnglishWordsEngine(base: FakeEngine(), dictionary: EnglishDictionary([]))
        engine.made = EnglishWordsEngine.Words(words)
        let other = EnglishWordsEngine(base: FakeEngine(), dictionary: EnglishDictionary([]), words: words)
        #expect(engine.words == other.words && engine.keys == other.keys && engine.keys == ["bedrock", "sagemaker"])
        engine.words = ["Kiro"]
        #expect(engine.keys == ["kiro"])
    }
}
