import Foundation

extension Doctor {
    static func autocomplete(_ facts: Facts, _ config: Config, _ t: Words) -> [Finding] {
        guard config.autocomplete else { return [] }
        guard let reason = Autocomplete.switchState(config, signedIn: facts.keySaved[.hosted] == true).reason else { return [] }
        let words = Autocomplete.Words(language: t.language)
        let again = [t.tr("现在用 AllInOneIME Cloud", "Now uses AllInOneIME Cloud"), words.destination(config)].compactMap { $0 }.joined(
            separator: t.tr("。", ". "))
        return [
            Finding(
                area: .provider, status: .warning, title: AIConfig.Text(language: t.language).autocompleteLabel,
                detail: reason == .turnOnAgain ? again : words.reason(reason),
                fix: reason == .turnOnAgain ? .turnOnAutocomplete : .openKeyField(.hosted))
        ]
    }
}
