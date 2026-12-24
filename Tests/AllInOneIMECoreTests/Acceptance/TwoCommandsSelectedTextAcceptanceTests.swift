import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

struct TwoCommandsSelectedTextAcceptanceTests {
    typealias Rig = TwoCommandsRig

    static let around = [(before: "Try ", after: " today"), (before: "", after: " is a command"), (before: "你好", after: " 谢谢")]

    @Test(arguments: TwoCommands.some, around.indices)
    func aNameInsideTheSelectedTextIsAPartOfThatText(_ pair: TwoCommands, _ index: Int) async throws {
        try await withInterfaceLanguage("en") {
            let text = Self.around[index].before + pair.alsoSecond + Self.around[index].after
            func asked(_ names: String) throws -> (rig: Rig, sent: RASent) {
                let rig = Rig(pair)
                rig.select(text)
                rig.open(names)
                try rig.act()
                #expect(rig.rig.requests == 1, "\(names): \(rig.rig.requests) requests")
                rig.expectShown(text, names)
                return (rig, try rig.sent())
            }
            let one = try asked(pair.opening), both = try asked(pair.written + " ")
            one.rig.expectOnlyTheFirst(one.sent, about: text)
            #expect(both.sent.lastUser == text, "\(both.sent.messages)")
            #expect(PresetCommand.allCases.allSatisfy { both.sent.system.contains($0.defaultPrompt(language: "en")) }, "\(both.sent.system)")
        }
    }
}
