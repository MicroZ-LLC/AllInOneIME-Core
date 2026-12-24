import Foundation
import Testing
@testable import AllInOneIMECore

struct AutocompleteChatTodayCase: Sendable, CustomTestStringConvertible {
    let name: String
    let context: Autocomplete.Context
    let config: Config
    let app: String?
    var testDescription: String { name }

    init(_ name: String, _ before: String, after: String = "", app: String? = ESRig.chatApp, words: [String] = [],
         _ change: (inout Config) -> Void = { _ in }) {
        self.name = name
        context = Autocomplete.Context(before: before, after: after)
        config = AutocompleteChatSend.config(words: words, change)
        self.app = app
    }
}

enum AutocompleteChatToday {
    static let draft = "Sounds good, see you"

    static let cases = [
        AutocompleteChatTodayCase("chat", draft),
        AutocompleteChatTodayCase("mail", draft, app: "com.apple.mail"),
        AutocompleteChatTodayCase("other", draft, app: ESRig.editor),
        AutocompleteChatTodayCase("chatHidden", "Hi Mia,\nMail anna@example.com about", after: "\nProject Falcon & more", words: ["Project Falcon"]),
        AutocompleteChatTodayCase("chatChinese", "好的，我先订"),
        AutocompleteChatTodayCase("gemini", draft) { $0.provider = .gemini },
        AutocompleteChatTodayCase("openai", draft) { $0.provider = .openai },
        AutocompleteChatTodayCase("bedrock", draft) { $0.provider = .bedrock },
    ]

    static let onDevice = AutocompleteChatTodayCase("onDevice", draft) { $0.provider = .apple }

    static func normal(_ body: String) -> String {
        let written = ((try? JSONSerialization.data(withJSONObject: [0.2])).map { String(decoding: $0, as: UTF8.self) } ?? "").dropFirst().dropLast()
        return body.replacingOccurrences(of: "\"temperature\":" + written, with: "\"temperature\":0.2")
    }

    static func sorted(_ body: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: AutocompleteChatSend.json(body), options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
