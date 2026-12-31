import Testing
@testable import AllInOneIMECore

struct AppClassTests {
    static let chatPrograms = [
        "win:WeChat.exe", "win:Weixin.exe", "win:slack.exe", "win:ms-teams.exe", "win:Telegram.exe", "win:MSTeams_8wekyb3d8bbwe!MSTeams",
    ]
    static let mailPrograms = ["win:OUTLOOK.EXE", "win:olk.exe", "win:Thunderbird.exe"]

    static func spellings(_ app: String) -> [String] { [app, app.lowercased(), app.uppercased()] }

    @Test(arguments: chatPrograms)
    func aWindowsChatProgramIsAChatInAnyLetterCase(app: String) {
        #expect(Self.spellings(app).map { AppClass(app: $0) } == [.chat, .chat, .chat])
    }

    @Test(arguments: mailPrograms)
    func aWindowsMailProgramIsMailInAnyLetterCase(app: String) {
        #expect(Self.spellings(app).map { AppClass(app: $0) } == [.mail, .mail, .mail])
    }

    @Test(arguments: [
        ("win:MSTeams_8wekyb3d8bbwe", AppClass.chat), ("win:slack.exe!Slack", .chat), ("win:olk.exe!Mail", .mail),
        ("win:notepad.exe!slack.exe", .other), ("win:!slack.exe", .other),
    ])
    func theProgramCountsAndTheAppIDAfterItDoesNot(app: String, expected: AppClass) {
        #expect(AppClass(app: app) == expected)
    }

    @Test(arguments: [
        "win:notepad.exe", "win:", "win:!", "", "win:slack", "win:notslack.exe", "win:slack.exe.bak", "slack.exe", "OUTLOOK.EXE",
        "MSTeams_8wekyb3d8bbwe!MSTeams", "win:com.apple.mail", "win:com.tinyspeck.slackmacgap", nil,
    ])
    func anythingElseIsNeitherChatNorMail(app: String?) {
        #expect(AppClass(app: app) == .other)
    }

    @Test(arguments: [
        ("com.tinyspeck.slackmacgap", AppClass.chat), ("com.tencent.xinWeChat", .chat), ("com.apple.mail", .mail),
        ("com.microsoft.Outlook", .mail), ("com.apple.TextEdit", .other),
    ])
    func aMacAppKeepsItsClass(app: String, expected: AppClass) {
        #expect(AppClass(app: app) == expected)
    }
}
