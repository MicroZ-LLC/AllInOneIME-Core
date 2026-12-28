import Testing
@testable import AllInOneIMECore

struct EnglishWordLastRowTests {
    @Test func downOnAWordInTheLastRowStaysThere() {
        let engine = EnglishWordsEngine(
            base: FilteringEngine(["bedro": ["笔"]]), dictionary: EnglishDictionary([]), words: ["Bedrock"])
        for letter in "bedro".utf8 { _ = engine.processKey(Int32(letter), mask: 0) }
        #expect(engine.snapshot().candidates.map(\.text) == ["笔", "Bedrock"])
        for _ in 0..<3 {
            _ = engine.processKey(RimeKey.down, mask: 0)
            #expect(engine.snapshot().highlighted == 1)
        }
        _ = engine.processKey(RimeKey.space, mask: 0)
        #expect(engine.takeCommit() == "Bedrock")
    }
}
