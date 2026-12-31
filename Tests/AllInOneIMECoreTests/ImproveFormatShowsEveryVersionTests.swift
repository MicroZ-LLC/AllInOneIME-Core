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
        #expect(try format("Fix it.\nGive 4 versions.").count == 4)
        #expect(try format("改一下。\n给 1 种说法。").count == 1)
        #expect(try format("Give 1 version.").count == 1)
        #expect(try format("Give 10 versions.").count == AICommand.limit)
        #expect(try format("Give 8 versions.").count == AICommand.limit)
    }

    @Test func aPromptWithoutANumberKeepsTheFormatOfTwo() throws {
        #expect(try format("Make it warmer.").count == 2)
        #expect(try format("Give 0 versions.").count == 2)
    }

    @Test(arguments: ["短句给 1 种说法，长句给 3 种说法。", "Give 3 versions at most.", "Don't Give 3 versions, just one.",
                      "Short texts:\nGive 1 versions.\nLong ones:\nGive 3 versions."])
    func aNumberWithAConditionIsLeftToTheInstructions(_ prompt: String) throws {
        #expect(try format(prompt).count == 2)
    }

    @Test func moreVersionsGetMoreRoomInTheAnswer() {
        let text = String(repeating: "这个功能太难用了。", count: 60)
        func room(_ prompt: String) -> Int? {
            var config = Config.default
            config.presetCommands = ["improve": PresetOverride(prompt: prompt)]
            return AICommand.request(AICommand.spec(WritingMode.improve, text: text, config: config), input: text, config: config).inferenceConfig.maxTokens
        }
        let three = room("Polish it.\nGive 3 versions."), six = room("Polish it.\nGive 6 versions.")
        #expect(room("Polish it.") == three)
        #expect((six ?? 0) > (three ?? 0), "\(String(describing: three)) \(String(describing: six))")
    }
}
