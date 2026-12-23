import Foundation

extension Autocomplete {
    public struct Words: Sendable {
        let words: InterfaceWords

        public init(language: String) { words = InterfaceWords(language: language) }

        public func model(_ config: Config, onDeviceAvailable: @autoclosure () -> Bool = true) -> String {
            guard case let .cloud(provider) = route(config) else {
                return words.tr("本机 Apple Intelligence", "Apple Intelligence on this Mac") + (onDeviceAvailable() ? "" : words.tr("，不可用", ", not available"))
            }
            let model = (provider == .bedrock ? config.modelId : config.settings(for: provider).model ?? "")
                .trimmingCharacters(in: .whitespaces)
            return model.isEmpty ? provider.displayName : provider.displayName + " · " + model
        }

        public func destination(_ config: Config) -> String? {
            let lines = destinationLines(config)
            guard lines.count > 1 else { return lines.first }
            let stop = words.tr("。", ". ")
            return lines.joined(separator: stop) + stop.trimmingCharacters(in: .whitespaces)
        }

        public func destinationLines(_ config: Config) -> [String] {
            switch route(config) {
            case .cloud:
                let name = model(config)
                var lines = [words.tr("每次停顿会把光标附近的文字发给 \(name)", "Each pause sends the text near the caret to \(name)")]
                if sendsMessages(config) {
                    lines.append(words.tr("在读得到消息的聊天 App（如 Slack、WhatsApp）里，最近的几条消息也一起发，包括别人发的",
                                          "In chat apps it can read, such as Slack and WhatsApp, the last messages go too, other people's included"))
                }
                if config.redaction.enabled { lines.append(words.tr("隐藏词会先去掉", "Hidden words are removed first")) }
                return lines
            case .onDevice:
                guard config.provider == .hosted else { return [] }
                return [words.tr("用的是 Apple Intelligence；设置自己的 AI 服务，灰字来得更快",
                                 "Uses Apple Intelligence; set your own AI provider for faster suggestions")]
            }
        }
    }
}

extension AIConfig {
    static func autocompleteNote(with provider: Provider, in config: Config, text: Text) -> String {
        guard config.autocomplete else { return "" }
        var next = config
        next.provider = provider
        let destination = Autocomplete.Words(language: text.language).destination(next)
        return destination.map { text.tr("。", ". ") + text.autocompleteLabel + text.tr("：", ": ") + $0 } ?? ""
    }
}
