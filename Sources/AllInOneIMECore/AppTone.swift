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

    public init(app: String?) {
        let id = app?.lowercased() ?? ""
        self = Self.chatApps.contains(id) ? .chat : Self.mailApps.contains(id) ? .mail : .other
    }

    public var tone: AppTone {
        switch self {
        case .chat: return .casual
        case .mail: return .formal
        case .other: return .natural
        }
    }
}
