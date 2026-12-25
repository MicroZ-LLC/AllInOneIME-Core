import Foundation

public enum AppTone: String, CaseIterable, Equatable, Sendable {
    case natural, casual, formal

    var wording: String {
        switch self {
        case .natural: return "natural and neutral, as a native speaker would normally write it"
        case .casual: return "casual and friendly, like chatting with a friend or a close colleague: relaxed everyday words, nothing stiff"
        case .formal: return "formal and polite, as for a manager, a client or an email: professional, courteous wording"
        }
    }

    public var rule: String {
        "Tone of the translation: \(wording). The tone changes only the wording: keep the meaning, the facts and the intent."
    }

    public var replyRule: String {
        "Tone of the replies: \(wording), unless the user's intent asks for another tone."
    }
}

public enum AppClass: Equatable, Sendable {
    case chat
    case mail
    case other

    static let chatApps: Set<String> = [
        "com.tencent.xinwechat", "com.tinyspeck.slackmacgap", "com.apple.mobilesms", "com.apple.ichat",
        "ru.keepcoder.telegram", "org.telegram.desktop", "com.tdesktop.telegram", "com.hnc.discord",
        "com.microsoft.teams", "com.microsoft.teams2", "net.whatsapp.whatsapp", "desktop.whatsapp",
        "org.whispersystems.signal-desktop", "jp.naver.line.mac", "com.electron.lark", "com.bytedance.lark",
        "com.bytedance.macos.feishu", "com.larksuite.larkapp",
    ]
    static let mailApps: Set<String> = [
        "com.apple.mail", "com.microsoft.outlook", "com.readdle.smartemail-mac", "com.readdle.sparkdesktop",
        "com.readdle.spark",
    ]

    static let chatPrograms: Set<String> = [
        "wechat.exe", "weixin.exe", "wxwork.exe", "qq.exe", "tim.exe", "discord.exe", "slack.exe", "teams.exe", "ms-teams.exe",
        "telegram.exe", "whatsapp.exe", "whatsapp.root.exe", "signal.exe", "line.exe", "feishu.exe", "lark.exe", "dingtalk.exe",
        "element.exe", "mattermost.exe", "skype.exe", "msteams_8wekyb3d8bbwe", "5319275a.whatsappdesktop_cv1g1gvanyjgm",
        "91750d7e.slack_8she8kybcnzg4", "telegrammessengerllp.telegramdesktop_t4vj0pshhgkwm",
    ]
    static let mailPrograms: Set<String> = [
        "outlook.exe", "olk.exe", "thunderbird.exe", "foxmail.exe", "hxoutlook.exe", "microsoft.outlookforwindows_8wekyb3d8bbwe",
    ]

    public init(app: String?) {
        let id = app?.lowercased() ?? ""
        if id.hasPrefix("win:") {
            let program = String(id.dropFirst(4).prefix { $0 != "!" })
            self = Self.chatPrograms.contains(program) ? .chat : Self.mailPrograms.contains(program) ? .mail : .other
        } else {
            self = Self.chatApps.contains(id) ? .chat : Self.mailApps.contains(id) ? .mail : .other
        }
    }

    public var tone: AppTone {
        switch self {
        case .chat: return .casual
        case .mail: return .formal
        case .other: return .natural
        }
    }
}
