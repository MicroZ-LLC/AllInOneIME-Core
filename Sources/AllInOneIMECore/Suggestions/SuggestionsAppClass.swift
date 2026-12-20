import Foundation

public enum SuggestionsAppClass: Equatable, Sendable {
    case ordinary
    case chat
    case codeEditor
    case none

    public init(app: String?, terminal: Bool) {
        let id = app?.lowercased() ?? ""
        if Self.isLauncher(id) || EnglishWords.isRemote(id) || PasswordManagers.contains(app) {
            self = .none
        } else if terminal || Self.isCodeEditor(id) {
            self = .codeEditor
        } else if Self.isChat(id) {
            self = .chat
        } else {
            self = .ordinary
        }
    }

    static let launchers = ["com.raycast.macos", "com.runningwithcrayons.alfred", "com.apple.spotlight", "at.obdev.launchbar"]
    static let launcherPrograms: Set<String> = ["powertoys.powerlauncher.exe", "flow.launcher.exe", "wox.exe"]

    static let chatApps = AppClass.chatApps.map { $0 } + [
        "com.google.chrome", "com.microsoft.edgemac", "com.brave.browser", "company.thebrowser.browser", "com.vivaldi.vivaldi",
        "com.operasoftware.opera", "im.riot.app", "mattermost.desktop", "org.zulip.zulip-electron", "chat.rocket",
        "com.alibaba.dingtalkmac", "com.skype.skype",
    ]
    static let chatPrograms: Set<String> = [
        "chrome.exe", "msedge.exe", "brave.exe", "arc.exe", "vivaldi.exe", "opera.exe", "slack.exe", "discord.exe", "teams.exe",
        "ms-teams.exe", "wechat.exe", "weixin.exe", "telegram.exe", "signal.exe", "whatsapp.exe", "element.exe",
        "mattermost.exe", "feishu.exe", "lark.exe", "dingtalk.exe", "skype.exe",
    ]

    static func isLauncher(_ id: String) -> Bool {
        matches(id, launchers, launcherPrograms)
    }

    static func isChat(_ id: String) -> Bool {
        matches(id, chatApps, chatPrograms)
    }

    static func isCodeEditor(_ id: String) -> Bool {
        CodeEditors.contains(id)
    }

    private static func matches(_ id: String, _ prefixes: [String], _ programs: Set<String>) -> Bool {
        if id.hasPrefix("win:") { return programs.contains(String(id.dropFirst(4))) }
        return prefixes.contains { prefix in
            id.hasPrefix(prefix) && (prefix.hasSuffix(".") || id == prefix || id.hasPrefix(prefix + "."))
        }
    }
}
