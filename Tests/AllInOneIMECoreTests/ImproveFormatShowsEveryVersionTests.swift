import Foundation
import Testing
@testable import AllInOneIMECore

struct ImproveFormatShowsEveryVersionTests {
    private func format(_ prompt: String?) throws -> [String] {
        var config = Config.default
        if let prompt { config.presetCommands = ["improve": PresetOverride(prompt: prompt)] }
        let system = AICommand.system(AICommand.spec(WritingMode.improve, text: "helo wrld", config: config, language: "en"))
        let block = try #require(system.components(separatedBy: "```").dropFirst().first)
        return block.components(separatedBy: "\n").filter { $0.hasPrefix("label: ") }
    }

    @Test func theDefaultPromptsThreeVersionsAreAllInTheFormat() throws {
        #expect(try format(nil).count == 3)
    }

    @Test func aNumberInThePromptIsTheNumberInTheFormat() throws {
        #expect(try format("Fix it. Give 4 versions.").count == 4)
        #expect(try format("改一下。给 1 种说法。").count == 1)
        #expect(try format("Give 8 versions.").count == AICommand.limit)
    }

    @Test func aPromptWithoutANumberKeepsTheFormatOfTwo() throws {
        #expect(try format("Make it warmer.").count == 2)
        #expect(try format("Give 0 versions.").count == 2)
    }
}
