import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct RewriteMarksEditAcceptanceTests {
    static let original = "明天3点开会，跟王总说一下"
    static let changed = "明天4点开会，跟王总说一下"

    func selecting(_ world: KRWorld) -> KRRig {
        let rig = KRRig(world)
        rig.host.document = Self.original
        rig.host.selection = 0..<rig.host.document.utf16.count
        return rig
    }

    func typed(_ instruction: String, answer: String, _ rig: KRRig) throws -> [PanelModel.Row] {
        rig.answers([answer])
        rig.start("@" + instruction, ticket: KRRig.element)
        try rig.finish()
        return try #require(rig.host.panel).rows
    }

    func withoutImprove() -> KRWorld {
        let world = KRWorld(language: "en")
        world.config.presetCommands["improve"] = PresetOverride(deleted: true)
        return world
    }

    @Test func theTypedRewriteIsMarkedWhenImproveIsDeleted() async throws {
        try await withInterfaceLanguage("en") {
            let world = withoutImprove()
            let rig = selecting(world)
            let rows = try typed("改正式一点", answer: Self.changed, rig)
            let sent = try RASent(try #require(RAStubProtocol.bodies(world.server).last))
            try #require(sent.lastUser.contains("<instruction>improve: 改正式一点"), "the premise: the typed rewrite: \(sent.lastUser)")
            let marks = try #require(rows.first { $0.text == Self.changed }?.marks, "\(rows.map(\.text))")
            #expect(marks.note == "3点 → 4点" && marks.spoken == "Check: 3点 became 4点", "\(marks)")
            #expect(marks.warned == [2..<4] && !marks.changed.isEmpty, "\(marks)")
        }
    }

    @Test(arguments: [false, true])
    func anInstructionForAnotherCommandOnASelectionIsNotMarked(_ improveDeleted: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let rig = selecting(improveDeleted ? withoutImprove() : KRWorld(language: "en"))
            let rows = try typed("translate 客气一点", answer: Self.changed, rig)
            #expect(rows.contains { $0.text.hasSuffix(Self.changed) }, "the premise: \(rows.map(\.text))")
            #expect(rows.allSatisfy { $0.marks == nil }, "\(rows.compactMap(\.marks))")
        }
    }

    @Test(arguments: ["question", "tidy"])
    func aFollowUpThatEditsInAnotherConversationIsNotMarked(_ command: String) async throws {
        try await withInterfaceLanguage("en") {
            let world = withoutImprove()
            world.config.customCommands = [CustomCommand(name: "tidy", type: .prompt, prompt: "Tidy this: {input}")]
            let rig = KRRig(world)
            try rig.ask("@\(command) " + Self.original, versions: [Self.original + "。"])
            rig.answers([Self.changed])
            rig.host.type("改成4点开会")
            rig.host.press(FakeHost.enter)
            try #require(rig.host.settle { rig.texts.contains { $0.contains(Self.changed) } && rig.host.composer.phase == .choosing })
            let rows = try #require(rig.host.panel).rows
            #expect(rows.allSatisfy { $0.marks == nil }, "\(rows.compactMap(\.marks))")
        }
    }
}
