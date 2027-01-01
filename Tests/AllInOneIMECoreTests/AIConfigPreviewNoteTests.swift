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
        "Französisch wurde hinzugefügt.", "Le français a été ajouté.",
    ])
    func aNoteThatSaysItIsDoneIsNotShownBeforeApply(_ text: String) async throws {
        #expect(try await note(text) == nil)
    }

    @Test(arguments: [
        "Styles can't be set for one app.", "Plugins cannot be changed here.", "文风不能按 App 单独设置。", "插件无法在这里修改。",
        "スタイルはアプリごとに設定できません。", "Stile lassen sich nicht pro App einstellen.", "Les styles ne se règlent pas par app.",
    ])
    func aNoteOnWhatIsLeftOutStays(_ text: String) async throws {
        #expect(try await note(text) == text)
    }
}
