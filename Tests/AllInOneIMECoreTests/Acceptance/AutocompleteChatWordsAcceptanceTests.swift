import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(FrontContextOn())
struct AutocompleteChatWordsAcceptanceTests {
    struct Text: Sendable {
        let language: String
        let window, hiding: Bool
        let lines: [String]
        let text: String
    }

    static let near = "Each pause sends the text near the caret to Claude API · claude-haiku-5-5"
    static let chats = "In chat apps it can read, such as Slack and WhatsApp, the last messages go too, other people's included"
    static let hidden = "Hidden words are removed first"
    static let nearChinese = "每次停顿会把光标附近的文字发给 Claude API · claude-haiku-5-5"
    static let chatsChinese = "在读得到消息的聊天 App（如 Slack、WhatsApp）里，最近的几条消息也一起发，包括别人发的"
    static let hiddenChinese = "隐藏词会先去掉"

    static let texts = [
        Text(language: "en", window: true, hiding: true, lines: [near, chats, hidden],
             text: "Each pause sends the text near the caret to Claude API · claude-haiku-5-5. In chat apps it can read, such as Slack and WhatsApp, the last messages go too, other people's included. Hidden words are removed first."),
        Text(language: "en", window: true, hiding: false, lines: [near, chats],
             text: "Each pause sends the text near the caret to Claude API · claude-haiku-5-5. In chat apps it can read, such as Slack and WhatsApp, the last messages go too, other people's included."),
        Text(language: "en", window: false, hiding: true, lines: [near, hidden],
             text: "Each pause sends the text near the caret to Claude API · claude-haiku-5-5. Hidden words are removed first."),
        Text(language: "en", window: false, hiding: false, lines: [near],
             text: "Each pause sends the text near the caret to Claude API · claude-haiku-5-5"),
        Text(language: "zh-Hans", window: true, hiding: true, lines: [nearChinese, chatsChinese, hiddenChinese],
             text: "每次停顿会把光标附近的文字发给 Claude API · claude-haiku-5-5。在读得到消息的聊天 App（如 Slack、WhatsApp）里，最近的几条消息也一起发，包括别人发的。隐藏词会先去掉。"),
        Text(language: "zh-Hans", window: true, hiding: false, lines: [nearChinese, chatsChinese],
             text: "每次停顿会把光标附近的文字发给 Claude API · claude-haiku-5-5。在读得到消息的聊天 App（如 Slack、WhatsApp）里，最近的几条消息也一起发，包括别人发的。"),
        Text(language: "zh-Hans", window: false, hiding: true, lines: [nearChinese, hiddenChinese],
             text: "每次停顿会把光标附近的文字发给 Claude API · claude-haiku-5-5。隐藏词会先去掉。"),
        Text(language: "zh-Hans", window: false, hiding: false, lines: [nearChinese],
             text: "每次停顿会把光标附近的文字发给 Claude API · claude-haiku-5-5"),
    ]

    static func config(window: Bool, hiding: Bool, on: Bool) -> Config {
        var config = Config.default
        config.provider = .anthropic
        (config.agentPageContext, config.autocomplete) = (window, on)
        config.redaction = RedactionSettings(enabled: hiding)
        return config
    }

    @Test(arguments: texts, [true, false])
    func p23_theSwitchSaysWhatGoesAndWhere(_ item: Text, autocompleteOn: Bool) {
        let words = Autocomplete.Words(language: item.language)
        let config = Self.config(window: item.window, hiding: item.hiding, on: autocompleteOn)
        #expect(words.destination(config) == item.text)
        #expect(words.destinationLines(config) == item.lines)
    }

    @Test func p23_whileTheWindowFeatureIsOffNoSentenceSaysMessagesGo() {
        Features.$frontContextInTests.withValue(false) {
            #expect(Autocomplete.Words(language: "en").destinationLines(Self.config(window: true, hiding: true, on: true)) == [Self.near, Self.hidden])
        }
    }

    @Test(arguments: [true, false], [true, false])
    func p23_onThisMacTheTextIsTodays(window: Bool, hiding: Bool) {
        var config = Self.config(window: window, hiding: hiding, on: true)
        let (english, chinese) = (Autocomplete.Words(language: "en"), Autocomplete.Words(language: "zh-Hans"))
        config.provider = .apple
        #expect(english.destination(config) == nil && chinese.destination(config) == nil)
        #expect(english.destinationLines(config).isEmpty && chinese.destinationLines(config).isEmpty)
        config.provider = .hosted
        #expect(english.destination(config) == "Uses Apple Intelligence; set your own AI provider for faster suggestions")
        #expect(chinese.destination(config) == "用的是 Apple Intelligence；设置自己的 AI 服务，灰字来得更快")
        #expect(english.destinationLines(config).count == 1 && chinese.destinationLines(config).count == 1)
    }

    @Test(arguments: texts)
    func p23_theChangeRowSaysTheSame(_ item: Text) throws {
        let chinese = item.language != "en"
        let asked = try AIConfig.parse(#"{"changes": [{"key": "autocomplete", "value": true}]}"#)
        let rows = AIConfig.check(asked, config: Self.config(window: item.window, hiding: item.hiding, on: false),
                                  environment: AutocompleteTests.assistant([.bedrock, .anthropic], chinese: chinese)).rows
        #expect(rows.map { $0.text(chinese: chinese) }
            == [(chinese ? "续写（Beta）：关 → 开。" : "Autocomplete (Beta): off → on. ") + item.text])
    }

    @Test func p30_theConfigFileHasNoNewKey() throws {
        #expect(Config.CodingKeys.allCases.map(\.rawValue).sorted() == AutocompleteChatRecorded.configKeys.sorted())
        let old = try JSONDecoder().decode(Config.self, from: Data(#"{"autocomplete":true,"provider":"anthropic"}"#.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let written = AutocompleteChatSend.json(String(decoding: try encoder.encode(old), as: UTF8.self))
        #expect(written.keys.sorted() == AutocompleteChatRecorded.writtenKeys.sorted())
        #expect(old.agentPageContext && old.autocomplete)
        #expect(try !JSONDecoder().decode(Config.self, from: Data("{}".utf8)).autocomplete)
    }
}
