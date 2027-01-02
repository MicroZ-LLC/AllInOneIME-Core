import Foundation

public struct FieldPlace: Equatable, Sendable {
    public var window: String?
    public var label: String?

    static let chatAppsWhoseFieldNamesTheChat: Set<String> = ["com.tinyspeck.slackmacgap", "win:slack.exe"]

    static let appsThatRenameTheirWindows: Set<String> = ["com.apple.textedit"]

    static let appsThatMayHoldManyChats: Set<String> = Set([
        "com.tencent.qq", "com.alibaba.dingtalkmac", "com.tencent.weworkmac", "us.zoom.xos", "com.skype.skype", "im.riot.app",
        "mattermost.desktop", "org.zulip.zulip-electron", "chat.rocket", "com.apple.safari", "com.apple.safaritechnologypreview",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "win:chrome.exe", "win:msedge.exe", "win:firefox.exe", "win:brave.exe", "win:vivaldi.exe", "win:opera.exe", "win:arc.exe",
        "win:browser.exe", "win:whale.exe", "win:360chrome.exe", "win:360se.exe", "win:qqbrowser.exe", "win:sogouexplorer.exe",
    ]).union(ChromiumBrowsers.ids.map { $0.lowercased() })

    public init(window: String? = nil, label: String? = nil) {
        self.window = window
        self.label = label
    }

    public static func tellsConversationsApart(_ place: FieldPlace?, app: String?) -> Bool {
        let id = app?.lowercased() ?? ""
        guard AppClass(app: app) == .chat || appsThatMayHoldManyChats.contains(id) else { return true }
        guard chatAppsWhoseFieldNamesTheChat.contains(id), let place else { return false }
        return place.window?.isEmpty == false && place.label?.isEmpty == false
    }
}

extension FieldTicket {
    func withoutChangingNames(in app: String?) -> FieldTicket {
        guard FieldPlace.appsThatRenameTheirWindows.contains(app?.lowercased() ?? "") else { return self }
        var ticket = self
        ticket.place?.window = nil
        return ticket
    }
}
