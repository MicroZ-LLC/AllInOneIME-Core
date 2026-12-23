import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct RefinedHeaderAcceptanceTests {
    typealias Rig = TwoCommandsRig

    static let neighbour = "make it sound like a friendly letter to a neighbour"
    static let colleague = "make it sound like a friendly letter to a colleague"

    static func refined(_ instructions: [String], language: String = "en", sourceLocation: SourceLocation = #_sourceLocation) throws -> [String] {
        let rig = Rig(.improveTranslate, selecting: true) { $0.uiLanguage = language }
        try rig.ask("@improve more formal", answering: ["The board will meet on Thursday."])
        for (round, instruction) in instructions.enumerated() {
            rig.type(instruction)
            rig.rig.answers(["Version \(round + 2)."])
            rig.host.press(shiftEnterKey)
            let answered = rig.host.settle(timeout: 20) { rig.composer.phase == .choosing && rig.listed.contains("Version \(round + 2).") }
            try #require(answered, "the premise: \(instruction) was asked: \(rig.composer.phase) \(rig.listed)", sourceLocation: sourceLocation)
        }
        let said = language == "en" ? "Refined: " : "已修改："
        let lines = rig.host.panel?.header ?? [], line = lines.first { $0.hasPrefix(said) }
        let header = try #require(line, "\(lines)", sourceLocation: sourceLocation)
        return header.dropFirst(said.count).components(separatedBy: " · ")
    }

    @Test(arguments: ["en", "zh-Hans"])
    func twoInstructionsThatDifferOnlyNearTheirEndsAreListedAsTwo(_ language: String) async throws {
        try await withInterfaceLanguage(language) {
            try #require(Self.neighbour.prefix(31) == Self.colleague.prefix(31) && Self.neighbour != Self.colleague)
            let steps = try Self.refined([Self.neighbour, Self.colleague], language: language)
            #expect(steps.count == 2 && !steps.contains { $0.contains("×") }, "\(steps)")
            #expect(steps.allSatisfy { $0.hasPrefix("make it sound like") }, "\(steps)")
        }
    }

    @Test func onlyTheOneThatWasGivenTwiceInARowIsCounted() async throws {
        try await withInterfaceLanguage("en") {
            let steps = try Self.refined([Self.neighbour, Self.neighbour, Self.colleague])
            #expect(steps.count == 2 && steps.first?.hasSuffix(" ×2") == true && steps.last?.contains("×") == false, "\(steps)")
        }
    }

    @Test(arguments: ["en", "zh-Hans"])
    func theSameInstructionTwiceInARowIsListedOnceWithItsCount(_ language: String) async throws {
        try await withInterfaceLanguage(language) {
            let steps = try Self.refined(["shorter", "shorter"], language: language)
            #expect(steps == ["shorter ×2"])
        }
    }

    @Test func theSameInstructionWithAnotherBetweenIsListedEachTime() async throws {
        try await withInterfaceLanguage("en") {
            let steps = try Self.refined(["shorter", "warmer", "shorter"])
            #expect(steps == ["shorter", "warmer", "shorter"])
        }
    }
}
