import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension LettersAsTypedTests {
    @Test(arguments: [["笑死我了", "像素文理"], ["笑死我了", "xswl", "像素文理"]])
    func afterRemovingTheLettersSpacePutsInTheHighlightedRow(_ librimes: [String]) async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.candidateLayout = .vertical
            let settings = config
            let engine = FilteringEngine(["xswl": librimes]), store = Self.store()
            store.typedAsLetters("xswl")
            var services = SessionServices(loadSettings: { settings })
            services.levelOne = { .engine(engine) }
            services.englishDictionary = { EnglishDictionary(["hello"]) }
            services.learned = store
            let host = FakeHost(services: services)
            host.focus()
            host.type("xswl")
            #expect(host.press(FakeHost.down) && host.composer.engineState.highlighted == 1)
            #expect(host.composer.engineState.candidates.map(\.text) == ["笑死我了", "xswl", "像素文理"])
            engine.told = []
            #expect(host.press(DeleteKeys.controlForwardDelete))
            #expect(host.composer.engineState.candidates.map(\.text) == ["笑死我了", "像素文理"])
            #expect(host.composer.engineState.highlighted == 1)
            #expect(engine.told.allSatisfy { !$0.hasPrefix("list") }, "\(engine.told)")
            host.press(FakeHost.space)
            #expect(host.document == "像素文理" && store.asTyped("xswl")?.place == .never, "\(host.document)")
        }
    }
}
