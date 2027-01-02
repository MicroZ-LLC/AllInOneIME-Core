import Foundation
import Testing
@testable import AllInOneIMECore

struct RemovedCandidatesFieldTests {
    private func service(_ platform: SettingsPlatform, _ text: String) throws -> (SettingsService, URL) {
        try ClipboardWindowsWordsTests().service(platform, text)
    }

    @Test func aRemovedCandidateComesBackFromTheSettingsOfAPC() throws {
        let (service, url) = try service(.windows, #"{"uiLanguage": "en", "inputLanguages": ["zh", "en"], "removedCandidates": ["你号", "尼豪"]}"#)
        let list = try #require(service.document().field("removedCandidates"))
        #expect(list.kind == .items && list.items?.map(\.title) == ["尼豪", "你号"])
        #expect(list.items?.allSatisfy { $0.actions == [SettingsAction.show] } == true)
        #expect((try? service.performNow(SettingsAction(field: "removedCandidates", name: SettingsAction.show, item: "你号")).get()) != nil)
        #expect(try Config.load(from: url).removedCandidates == ["尼豪"])
    }

    @Test(arguments: [SettingsPlatform.mac, .windows])
    func noListWithoutAny(platform: SettingsPlatform) throws {
        let (service, _) = try service(platform, #"{"inputLanguages": ["zh", "en"]}"#)
        #expect(service.document().field("removedCandidates") == nil)
    }
}
