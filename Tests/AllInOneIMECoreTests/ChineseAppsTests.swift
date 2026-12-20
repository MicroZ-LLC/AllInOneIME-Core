import Testing
@testable import AllInOneIMECore

struct ChineseAppsTests {
    let weChat = "com.tencent.xinWeChat"

    @Test func weChatStartsInChineseWhereChineseIsTyped() {
        var config = Config.default
        config.defaultInput = .english
        #expect(config.startingInput(in: weChat, among: [.english, .chinese]) == .chinese)
        #expect(config.startingInput(in: "com.apple.mail", among: [.english, .chinese]) == .english)
        #expect(config.startingInput(in: weChat, among: [.english, .french]) == .english)
    }

    @Test func theAppsOwnSettingAndWhatWasLearnedComeFirst() {
        var config = Config.default
        config.defaultInput = .english
        #expect(config.startingInput(in: weChat, among: [.english, .chinese], code: false, learned: .language(.english)) == .language(.english))
        config.changeProfile(for: weChat) { $0.inputLanguage = .english }
        #expect(config.startingInput(in: weChat, among: [.english, .chinese]) == .english)
    }
}
