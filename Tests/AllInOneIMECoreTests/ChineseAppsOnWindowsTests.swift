import AllInOneIMECore
import Testing

struct ChineseAppsOnWindowsTests {
    @Test(arguments: ["win:weixin.exe", "win:WeChat.exe", "com.tencent.xinWeChat"])
    func weChatStartsInChinese(app: String) {
        var config = Config.default
        config.defaultInput = .english
        #expect(config.startingInput(in: app, among: [.english, .chinese]) == .chinese)
        #expect(config.startingInput(in: app, among: [.english]) == .english)
        config.changeProfile(for: app) { $0.inputLanguage = .english }
        #expect(config.startingInput(in: app, among: [.english, .chinese]) == .english)
    }

    @Test func otherAppsStartAsTheSettingsSay() {
        var config = Config.default
        config.defaultInput = .english
        #expect(config.startingInput(in: "win:slack.exe", among: [.english, .chinese]) == .english)
    }
}
