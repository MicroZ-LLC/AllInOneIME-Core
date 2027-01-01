import AllInOneIMECore
import Testing

struct WeChatOnWindowsStartsInChineseAcceptanceTests {
    static let apps = ["win:weixin.exe", "win:wechat.exe"]

    static func start(_ app: String, _ inputs: [Language], _ change: (inout Config) -> Void = { _ in }) -> Input {
        var config = Config.default
        config.setOrder(inputs)
        config.defaultInput = .english
        change(&config)
        return config.startingInput(in: app, among: config.inputLanguages, code: false)
    }

    @Test(arguments: apps)
    func itStartsInChineseWhenChineseIsAmongTheInputs(_ app: String) {
        #expect(Self.start(app, [.english, .chinese]) == .language(.chinese))
        #expect(Self.start(app, [.english, .french]) == .language(.english), "no Chinese to start in")
        #expect(Self.start("win:notepad.exe", [.english, .chinese]) == .language(.english), "another app starts as set")
    }

    @Test(arguments: apps)
    func theAppsOwnSettingWins(_ app: String) {
        let input = Self.start(app, [.english, .chinese, .french]) { config in
            config.changeProfile(for: app) { $0.inputLanguage = .french }
        }
        #expect(input == .language(.french))
    }
}
