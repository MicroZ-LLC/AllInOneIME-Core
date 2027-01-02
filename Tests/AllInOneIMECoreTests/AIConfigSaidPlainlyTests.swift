import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigSaidPlainlyTests {
    func rate(_ sentence: String, _ value: Int) async throws -> Int {
        var config = Config.default
        config.typeOutRate = 16
        let model = AIConfigTests.GuidedStub(answer: #"{"changes": [{"key": "typeOutRate", "value": \#(value)}]}"#)
        let answer = try await AIConfigService(client: ChatClient(apple: model)).ask(sentence, context: .init(config: config))
        return try AIConfig.parse(answer.text).changes.count
    }

    @Test(arguments: [("键盘快一点", 12), ("type faster", 12), ("打字慢一点", 30), ("type slower", 30)])
    func aSpeedTheWrongWayIsNotOffered(_ sentence: String, _ value: Int) async throws {
        #expect(try await rate(sentence, value) == 0)
    }

    @Test(arguments: [
        ("键盘快一点", 24), ("type faster", 24), ("打字慢一点", 8), ("太快了，慢一点", 8), ("too fast, type slower", 8), ("别那么快", 8), ("type 12 letters a second", 12),
        ("no faster than 10 letters a second", 10),
    ])
    func aSpeedTheRightWayStays(_ sentence: String, _ value: Int) async throws {
        #expect(try await rate(sentence, value) == 1)
    }

    func line(_ sentence: String, _ note: String, chinese: Bool) throws -> String {
        let proposal = AIConfig.Proposal(changes: [], note: note)
        let env = AIConfig.Environment(chinese: chinese, typedText: sentence)
        return AIConfig.failureLine(.notUnderstood, proposal: proposal, config: .default, environment: env)
    }

    @Test func aReasonInAnotherLanguageGivesWayToOurOwnLine() throws {
        let english = "The requested setting isn't supported."
        #expect(try line("输入框大一点", english, chinese: true) == "没能把这句话变成设置")
        #expect(try line("a bigger box", english, chinese: true) == english)
        #expect(try line("a bigger box", english, chinese: false) == english)
        #expect(try line("输入框大一点", "输入框的大小不能改。", chinese: true) == "输入框的大小不能改。")
    }
}
