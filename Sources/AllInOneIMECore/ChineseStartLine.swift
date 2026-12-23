import Foundation

public struct ChineseStartLine: Equatable, Sendable {
    public enum Pack: Equatable, Sendable { case missing, downloading(Double?), ready, failed(String) }
    public enum Action: Equatable, Sendable { case change, retry }

    public var text: String
    public var action: Action?
    public var choices: [ChineseTyping]
    public var help: String?
    public var actionTitle: String?
    public var changeTitle: String?
    public var choiceTitles: [String] = []
    public var spoken: String
    public var chooseTitle: String

    public static func make(_ setup: ChineseSetup, pack: Pack, language: String) -> ChineseStartLine? {
        let words = InterfaceWords(language: language == "zh" ? "zh-Hans" : language)
        switch setup {
        case .none:
            return nil
        case let .ask(choices):
            var line = ChineseStartLine(words: words, text: words.tr("中文打法：选一种", "How do you type Chinese?"))
            line.choices = choices
            line.choiceTitles = titles(choices, language: language)
            return line
        case let .chosen(typing):
            return chosen(typing, pack: pack, words: words, language: language)
        }
    }

    private init(words: InterfaceWords, text: String) {
        (self.text, spoken, choices) = (text, text, [])
        chooseTitle = words.tr("选择…", "Choose…")
    }

    private static func chosen(_ typing: ChineseTyping, pack: Pack, words: InterfaceWords,
                               language: String) -> ChineseStartLine {
        let name = typing.name(in: language)
        let plain = words.tr("中文打法：\(name)", "Chinese: \(name)")
        var line = ChineseStartLine(words: words, text: plain)
        line.action = .change
        switch pack {
        case .missing:
            break
        case let .downloading(fraction):
            if let fraction {
                let percent = Int((min(max(fraction, 0), 1) * 100).rounded(.down))
                line.text = words.tr("中文打法：\(name) · 正在下载 \(percent)%", "Chinese: \(name) · Downloading \(percent)%")
            } else {
                line.text = words.tr("中文打法：\(name) · 正在下载", "Chinese: \(name) · Downloading")
            }
            line.spoken = line.text
        case .ready:
            line.text = "\(plain) ✓"
            line.spoken = words.tr("中文打法：\(name)，已选好", "Chinese: \(name), ready")
        case let .failed(reason):
            line.text = words.tr("中文打法：\(name) · 下载失败，先用英文", "Chinese: \(name) · Download failed, English still works")
            line.spoken = line.text
            line.action = .retry
            line.help = reason
            line.changeTitle = words.tr("更换", "Change")
        }
        line.actionTitle = line.action == .retry ? words.tr("重试", "Try Again") : words.tr("更换", "Change")
        return line
    }

    private static func titles(_ choices: [ChineseTyping], language: String) -> [String] {
        let names = choices.map { $0.name(in: language) }
        return zip(choices, names).map { choice, name in
            names.filter { $0 == name }.count > 1 ? "\(name) · \(choice.characters.name(in: language))" : name
        }
    }
}
