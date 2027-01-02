import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigPreviewNoteTests {
    func note(_ note: String) async throws -> String? {
        let answer = #"{"changes": [{"key": "outputLanguages", "value": ["en", "fr"]}], "note": "\#(note)"}"#
        let service = AIConfigService(client: ChatClient(apple: AIConfigTests.GuidedStub(answer: answer)))
        let proposal = try AIConfig.parse(try await service.ask("translate into English and French", context: .init(config: .default)).text)
        #expect(proposal.changes.count == 1)
        return try AIConfig.preview(proposal, config: .default, environment: AIConfig.Environment()).get().note
    }

    @Test(arguments: [
        "French has been added to the output languages as requested.", "已把法语加到翻译语言。", "フランス語を追加しました。", "프랑스어를 추가했습니다.",
        "Französisch wurde hinzugefügt.", "Le français a été ajouté.", "WeChat now has no AI, and the style is set to formal.",
    ])
    func theAIsWordsAreNotShownBesideAPreview(_ text: String) async throws {
        #expect(try await note(text) == nil)
    }

    @Test func theChangeStaysWhenOnlyItsNoteGoes() async throws {
        let answer = #"{"changes": [{"key": "appProfiles.*.noAI", "app": "WeChat", "value": true}], "note": "WeChat now has no AI."}"#
        let service = AIConfigService(client: ChatClient(apple: AIConfigTests.GuidedStub(answer: answer)))
        let proposal = try AIConfig.parse(try await service.ask("no AI in WeChat", context: .init(config: .default)).text)
        #expect(proposal == .init(changes: [.init(key: .app("WeChat", .noAI), value: .bool(true))]))
    }

    @Test func whyNothingChangesIsStillSaid() async throws {
        let answer = #"{"changes": [], "note": "Plugins can't be changed here."}"#
        let service = AIConfigService(client: ChatClient(apple: AIConfigTests.GuidedStub(answer: answer)))
        #expect(try AIConfig.parse(try await service.ask("remove a plugin", context: .init(config: .default)).text).note == "Plugins can't be changed here.")
    }
}
