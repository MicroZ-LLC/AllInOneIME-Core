import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct RewriteMarksPanelTests {
    static let original = "明天3点开会，跟王总说一下"

    func rows(_ command: String, versions: [String]) throws -> (KRRig, [PanelModel.Row]) {
        let rig = KRRig(KRWorld(language: "en"))
        try rig.ask(command, versions: versions)
        return (rig, try #require(rig.host.panel).rows)
    }

    func marks(_ rows: [PanelModel.Row], _ text: String) -> PanelModel.RowMarks? {
        rows.first { $0.text == text }?.marks
    }

    @Test func aChangedValueIsMarkedAndSaidAtTheRowsEnd() async throws {
        try await withInterfaceLanguage("en") {
            let (_, rows) = try rows("@improve " + Self.original,
                                     versions: ["明天4点开会，跟王总说一下", "明天3点开会，和王总说一声"])
            let changed = try #require(marks(rows, "明天4点开会，跟王总说一下"))
            #expect(changed.note == "3点 → 4点" && changed.spoken == "Check: 3点 became 4点", "\(changed)")
            #expect(changed.warned == [2..<4] && !changed.changed.isEmpty, "\(changed)")
            let reworded = try #require(marks(rows, "明天3点开会，和王总说一声"))
            #expect(reworded.note.isEmpty && reworded.spoken.isEmpty && reworded.warned.isEmpty, "\(reworded)")
            #expect(rows.first { $0.comment == "Original" }?.marks == nil)
        }
    }

    @Test func moreThanTwoNotesAreCounted() async throws {
        try await withInterfaceLanguage("en") {
            let (_, rows) = try rows("@improve 周五3点带100元和5个人来", versions: ["周四4点带200元和6个人来"])
            let found = try #require(marks(rows, "周四4点带200元和6个人来"))
            #expect(found.note == "周五 → 周四 · 3点 → 4点 · +2", "\(found.note)")
        }
    }

    @Test func aTranslationAndAnotherCommandGetNoMarks() async throws {
        try await withInterfaceLanguage("en") {
            let (_, translated) = try rows("@improve " + Self.original, versions: ["Meet at 4 and tell Mr. Wang"])
            #expect(translated.allSatisfy { $0.marks == nil })
            let (_, asked) = try rows("@question " + Self.original, versions: ["明天4点开会，跟王总说一下"])
            #expect(asked.allSatisfy { $0.marks == nil })
        }
    }

    @Test func aRewriteOfTheSelectionAsAskedIsMarkedAndTheAskedValueIsNotWarned() async throws {
        try await withInterfaceLanguage("en") {
            let rig = KRRig(KRWorld(language: "en"))
            rig.host.document = Self.original
            rig.host.selection = 0..<rig.host.document.utf16.count
            rig.answers(["明天4点开会，跟李总说一下"])
            rig.start("@improve 改成4点", ticket: KRRig.element)
            try rig.finish()
            let shown = try #require(rig.host.panel).rows
            let found = try #require(marks(shown, "明天4点开会，跟李总说一下"))
            #expect(found.note == "王总 → 李总", "\(found)")
        }
    }

    @Test func onlyTheLatestRoundIsMarked() async throws {
        try await withInterfaceLanguage("en") {
            let (rig, _) = try rows("@improve " + Self.original, versions: ["明天4点开会，跟王总说一下", "明天3点开会，告诉王总"])
            rig.answers(["明天5点开会，跟王总说一下"])
            rig.host.type("later")
            rig.host.press(FakeHost.enter)
            try #require(rig.host.settle { rig.texts.contains { $0.hasSuffix("明天5点开会，跟王总说一下") } && rig.host.composer.phase == .choosing })
            let all = try #require(rig.host.panel).rows
            #expect(all.filter { $0.marks != nil }.map(\.text) == ["明天5点开会，跟王总说一下"], "\(all.map(\.text))")
            #expect(all.first { $0.marks != nil }?.marks?.note == "3点 → 5点")
        }
    }
}
