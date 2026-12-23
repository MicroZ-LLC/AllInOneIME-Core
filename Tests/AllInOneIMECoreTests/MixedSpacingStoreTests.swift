import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("The spacing habit in the learned file")
struct MixedSpacingStoreTests {
    @Test func aBrokenValueIsLeftOutAndTheRestLoads() throws {
        let file = TestScratch.temporary("mixed-spacing-broken-\(UUID().uuidString).json")
        let kept = #"{"mixedSpacing":"yes","typosOff":{"com.example.chat":{"app":"com.example.chat","since":0}}}"#
        try Data(kept.utf8).write(to: file)
        let learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        #expect(!learned.spacesMixedText && learned.typosOff(in: "com.example.chat"))
    }

    @Test func aPickByMouseIsFollowedToo() {
        let learned = LearnedStore(file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        for _ in 0..<3 { learned.mixedSpacing(.spacedByUser) }
        let rig = AutoLanguageRig(start: .chinese, englishWords: [], learned: learned)
        let engine = FakeEngine()
        engine.dictionary = ["women": ["我们"], "bedrock": ["Bedrock"]]
        let field = rig.field(engine: engine)
        field.type("women ")
        field.type("bedrock")
        field.send(.pick(0))
        field.type("women ")
        #expect(field.document == "我们 Bedrock 我们")
    }
}
