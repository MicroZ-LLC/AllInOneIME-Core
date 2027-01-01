import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct RemovedCandidatesSettingsAcceptanceTests {
    private struct Desk {
        let service: SettingsService
        let url: URL

        init(_ platform: SettingsPlatform, removed: [String], language: String = "en") throws {
            let folder = TestScratch.temporary("removed-settings-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            url = folder.appendingPathComponent("config.json")
            let config: [String: Any] = ["uiLanguage": language, "inputLanguages": ["zh", "en"], "removedCandidates": removed]
            try JSONSerialization.data(withJSONObject: config).write(to: url)
            let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
            service = SettingsService(
                store: SettingsStore(configURL: url), platform: platform, library: library, secrets: APIKeys.Keychain.inMemory())
        }

        var fields: [SettingsDocument.Field] { service.document().sections.flatMap(\.fields) }

        func list(of text: String) -> SettingsDocument.Field? {
            fields.first { $0.items?.contains { $0.title == text } == true }
        }

        func restore(_ text: String) throws -> Bool {
            let list = try #require(list(of: text)), item = try #require(list.items?.first { $0.title == text })
            let name = try #require(item.actions?.first, "the row has its button")
            guard case .success = service.performNow(SettingsAction(field: list.id, name: name, item: item.id)) else { return false }
            return true
        }

        func kept() throws -> [String] { try Config.load(from: url).removedCandidates }
    }

    private static let many = (1...320).map { "删\($0)" }

    @Test func theRemovedAreListedTheNewestFirst() throws {
        let desk = try Desk(.windows, removed: ["你号", "尼豪", "Kubernets"])
        #expect(desk.list(of: "你号")?.items?.map(\.title) == ["Kubernets", "尼豪", "你号"])
        #expect(desk.list(of: "你号")?.label == "Removed candidates")
    }

    @Test func atMostThreeHundredAreShownAndOneBroughtBackMakesRoom() throws {
        let desk = try Desk(.windows, removed: Self.many)
        #expect(desk.list(of: "删320")?.items?.map(\.title) == Self.many.suffix(300).reversed())
        #expect(desk.list(of: "删20") == nil)
        #expect(try desk.restore("删200"))
        let shown = try #require(desk.list(of: "删320")?.items?.map(\.title))
        #expect(shown.count == 300 && shown.last == "删20" && !shown.contains("删200"))
        #expect(try desk.kept() == Self.many.filter { $0 != "删200" }, "the older ones aren't lost")
    }

    @Test func eachCanBeBroughtBackUntilNoListIsLeft() throws {
        let removed = ["你号", "尼豪", "Kubernets"]
        let desk = try Desk(.windows, removed: removed)
        for (index, text) in removed.enumerated() {
            #expect(try desk.restore(text))
            #expect(try desk.kept() == Array(removed.dropFirst(index + 1)))
            #expect(desk.list(of: text) == nil)
        }
        #expect(!desk.fields.contains { $0.label == "Removed candidates" })
    }

    @Test func theMacsDocumentHasNone() throws {
        let desk = try Desk(.mac, removed: ["你号", "尼豪"])
        #expect(desk.list(of: "你号") == nil && !desk.fields.contains { $0.label == "Removed candidates" })
        #expect(try desk.kept() == ["你号", "尼豪"])
    }

    @Test func theListHasItsNameInChinese() throws {
        #expect(try Desk(.windows, removed: ["你号"], language: "zh-Hans").list(of: "你号")?.label == "删掉的候选词")
    }
}
