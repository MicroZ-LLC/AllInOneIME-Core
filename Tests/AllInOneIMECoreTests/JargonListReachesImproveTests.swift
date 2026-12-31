import Foundation
import Testing
@testable import AllInOneIMECore

struct JargonListReachesImproveTests {
    private let terms = [JargonEntry(term: "PRFAQ", meaning: "a new-feature proposal")]

    private func system(_ mode: WritingMode, _ config: Config, _ terms: [JargonEntry]) -> String {
        AICommand.system(AICommand.spec(mode, text: "the proposal is late", config: config, language: "en", jargon: { _ in terms }))
    }

    @Test func theDefaultPromptGetsTheUsersTerms() {
        #expect(system(.improve, .default, terms).contains("PRFAQ (a new-feature proposal)"))
    }

    @Test func withoutTermsOrForATranslationNothingIsAdded() {
        #expect(!system(.improve, .default, []).contains("own terms"))
        #expect(!system(.translate, .default, terms).contains("PRFAQ"))
    }

    @Test func aPromptThatAsksForJargonKeepsItsWording() {
        var config = Config.default
        config.presetCommands = ["improve": PresetOverride(prompt: "Make it corporate jargon.")]
        #expect(system(.improve, config, terms).contains("Where the instructions ask for jargon"))
    }

    @Test func theChineseDefaultPromptGetsThemToo() {
        var config = Config.default
        config.presetCommands = ["improve": PresetOverride(prompt: PresetCommand.improve.defaultPrompt(language: "zh-Hans"))]
        #expect(system(.improve, config, terms).contains("PRFAQ"))
    }

    @Test func aPromptOfTheUsersOwnThatDoesNotAskForJargonGetsNone() {
        var config = Config.default
        config.presetCommands = ["improve": PresetOverride(prompt: "Make this clearer.")]
        #expect(!system(.improve, config, terms).contains("PRFAQ"))
    }
}
