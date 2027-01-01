@testable import AllInOneIMECore
import Testing

struct WeekStatsPrivacyNoteTests {
    @Test(arguments: ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "pt-BR"])
    func itNamesTheComputerItIsOn(_ language: String) {
        #expect(WeekStatsText.privacyNote(language: language, on: .mac).contains("Mac"))
        #expect(!WeekStatsText.privacyNote(language: language, on: .windows).contains("Mac"))
    }

    @Test func aPCIsCalledOne() {
        #expect(WeekStatsText.privacyNote(language: "zh-Hans", on: .windows) == "统计只存在这台电脑上，不同步，也不上传。")
        #expect(WeekStatsText.privacyNote(language: "en", on: .windows) == "These stats stay on this PC: never synced, never uploaded.")
    }
}
