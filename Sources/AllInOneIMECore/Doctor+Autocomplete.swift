import Foundation

extension Doctor {
    static func autocomplete(_ facts: Facts, _ config: Config, _ t: Words) -> [Finding] {
        guard config.autocomplete else { return [] }
        let asks = config.autocompleteConfig(ready: { canTestConnection(facts, provider: $0) }, apple: facts.apple)
        let reason = Autocomplete.switchState(config, asks: asks, signedIn: facts.keySaved[.hosted] == true).reason
        guard let reason, reason != .noFasterAI else { return [] }
        return [Finding(area: .provider, status: .warning, title: AIConfig.Text(language: t.language).autocompleteLabel,
                        detail: Autocomplete.Words(language: t.language).reason(reason),
                        fix: reason == .signIn ? .openKeyField(.hosted) : nil)]
    }
}
