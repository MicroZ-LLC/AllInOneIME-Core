import Foundation

extension Doctor {
    static func autocomplete(_ facts: Facts, _ config: Config, _ t: Words) -> [Finding] {
        guard config.autocomplete else { return [] }
        let asks = config.autocompleteConfig(ready: { canTestConnection(facts, provider: $0) }, apple: facts.apple)
        let reason = Autocomplete.switchState(config, asks: asks, signedIn: facts.keySaved[.hosted] == true).reason
        guard let asks, let reason, reason != .noFasterAI else { return [] }
        let words = Autocomplete.Words(language: t.language)
        let again = [t.tr("现在用 AllInOneIME Cloud", "Now uses AllInOneIME Cloud"), words.destination(asks)].compactMap { $0 }.joined(separator: t.tr("。", ". "))
        return [Finding(area: .provider, status: .warning, title: AIConfig.Text(language: t.language).autocompleteLabel,
                        detail: reason == .turnOnAgain ? again : words.reason(reason),
                        fix: reason == .turnOnAgain ? .turnOnAutocomplete : .openKeyField(.hosted))]
    }
}
