import Foundation

extension Autocomplete {
    public struct Words: Sendable {
        let words: InterfaceWords

        public init(language: String) { words = InterfaceWords(language: language) }

        public func destination(_ config: Config) -> String {
            let lines = destinationLines(config)
            guard lines.count > 1 else { return lines[0] }
            let stop = words.tr("。", ". ")
            return lines.joined(separator: stop) + stop.trimmingCharacters(in: .whitespaces)
        }

        public func destinationLines(_ config: Config) -> [String] {
            let name = Provider.hosted.displayName
            var lines = [words.tr("每次停顿会把光标附近的文字发给 \(name)", "Each pause sends the text near the caret to \(name)")]
            if sendsMessages(config) {
                lines.append(
                    words.tr(
                        "在读得到消息的聊天 App（如 Slack、WhatsApp）里，最近的几条消息也一起发，包括别人发的",
                        "In chat apps it can read, such as Slack and WhatsApp, the last messages go too, other people's included"))
            }
            if config.redaction.enabled { lines.append(words.tr("隐藏词会先去掉", "Hidden words are removed first")) }
            return lines
        }

        public func reason(_ reason: Reason) -> String {
            switch reason {
            case .signIn:
                return words.tr("登录 AllInOneIME 后才能用", "Sign in to AllInOneIME to use it")
            case .turnOnAgain:
                return words.tr("续写现在用 AllInOneIME Cloud，请重新打开", "Autocomplete now uses AllInOneIME Cloud; turn it on again")
            case .usedUp:
                return words.tr("今天的续写次数用完了", "Today's suggestions are used up")
            }
        }
    }
}

extension AIConfig {
    static func checkAutocomplete(_ value: JSONValue, in config: Config, text: Text) -> Row? {
        let (label, path) = (text.autocompleteLabel, Key.autocomplete.path)
        guard case let .bool(on) = value else { return Row(key: path, label: label, status: .refused(text.notValid)) }
        guard on ? !config.autocompleteAgreed : config.autocomplete else { return nil }
        let destination = on ? Autocomplete.Words(language: text.language).destination(config) : nil
        return Row(
            key: path, label: label, old: text.onOff(!on),
            new: text.onOff(on) + (destination.map { text.tr("。", ". ") + $0 } ?? ""), status: .change, edit: .autocomplete(on))
    }

    static func agree(to edit: Edit, in config: inout Config) {
        if edit == .autocomplete(true) { config.turnAutocomplete(true) }
    }
}
