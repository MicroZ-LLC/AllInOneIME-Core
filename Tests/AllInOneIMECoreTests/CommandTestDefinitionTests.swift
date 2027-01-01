import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct CommandTestDefinitionTests {
    private func test(_ definition: [String: AIConfig.JSONValue], sample: String, confirmed: Bool = false, _ rig: SettingsRig) async
        -> Result<SettingsActionOutcome, SettingsProblem>
    {
        let value: [String: AIConfig.JSONValue] = [
            "sample": .string(sample), "confirmed": .bool(confirmed), "definition": .object(definition),
        ]
        return await rig.service.perform(SettingsAction(field: "commands.custom", name: "test", value: .object(value)))
    }

    @Test func oneNotSavedYetRunsAsItIsInTheEditor() async throws {
        let rig = try SettingsRig("")
        #expect(rig.field("commands.custom")?.textActions == ["test"] && rig.field("commands.custom")?.placeholder == "Sample input")
        let hello: [String: AIConfig.JSONValue] = ["name": .string("hello"), "type": .string("snippet"), "text": .string("Hi {input}!")]
        #expect(try await test(hello, sample: "Ann", rig).get().message == "✓ Hi Ann!")
        #expect(rig.field("commands.custom")?.items?.isEmpty == true, "trying it saves nothing")
        #expect(SettingsRig.problem(await test(["name": .string("x")], sample: "", rig))?.code == .badValue)
    }

    @Test func anInstructionIsSentOnlyOnceAgreed() async throws {
        let rig = try SettingsRig("")
        rig.service.commandTestAI = { command, sample in "\(command.prompt ?? "") \(sample)" }
        let polite: [String: AIConfig.JSONValue] = ["name": .string("polite"), "type": .string("prompt"), "prompt": .string("Be polite:")]
        #expect(SettingsRig.problem(await test(polite, sample: "go away", rig))?.code == .confirm)
        #expect(try await test(polite, sample: "go away", confirmed: true, rig).get().message == "✓ Be polite: go away")
    }
}
