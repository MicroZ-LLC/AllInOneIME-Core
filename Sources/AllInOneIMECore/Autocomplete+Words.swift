import Foundation

extension Autocomplete {
    public struct Words: Sendable {
        let words: InterfaceWords

        public init(language: String) { words = InterfaceWords(language: language) }

        public func model(_ config: Config, onDeviceAvailable: @autoclosure () -> Bool = true) -> String {
            guard case let .cloud(provider) = route(config) else {
                return words.tr("本机 Apple Intelligence", "Apple Intelligence on this Mac") + (onDeviceAvailable() ? "" : words.tr("，不可用", ", not available"))
            }
            if provider == .hosted { return provider.displayName }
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
                return []
            }
        }

        public func reason(_ reason: Reason) -> String {
            switch reason {
            case .noFasterAI:
                return words.tr("选了 CLI、又没有更快的 AI 时，续写不会运行（设置 →「AI」）",
                                "With a CLI chosen and no faster AI, autocomplete doesn't run (Settings → AI)")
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
        return Row(key: path, label: label, old: text.onOff(!on),
                   new: text.onOff(on) + (destination.map { text.tr("。", ". ") + $0 } ?? ""), status: .change, edit: .autocomplete(on))
    }

    static func namingWhereAutocompleteGoes(_ rows: [Row], config: Config, text: Text) -> [Row] {
        var written = config
        apply(rows.compactMap(\.edit).filter { $0 != .autocomplete(true) }, to: &written)
        return rows.compactMap { $0.edit == .autocomplete(true) ? checkAutocomplete(.bool(true), in: written, text: text) : $0 }
    }

    static func agree(to edit: Edit, in config: inout Config) {
        switch edit {
        case .autocomplete(true), .provider(.hosted): if config.autocomplete { config.turnAutocomplete(true) }
        default: break
        }
    }

    static func autocompleteNote(with provider: Provider, in config: Config, text: Text) -> String {
        guard config.autocomplete else { return "" }
        var next = config
        next.provider = provider
        let destination = Autocomplete.Words(language: text.language).destination(next)
        return destination.map { text.tr("。", ". ") + text.autocompleteLabel + text.tr("：", ": ") + $0 } ?? ""
    }
}
