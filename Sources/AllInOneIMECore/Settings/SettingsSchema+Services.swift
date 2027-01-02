import Foundation

extension SettingsSchema {
    func serviceChoices() -> [(Choice, [SettingsPlatform]?)] {
        let offered = Provider.offered(apple: platform == .mac ? AppleModel.system.availability : .unsupportedSystem)
        let everywhere: Set<SessionAgent> = [.claude, .codex]
        let clis = QuestionBackend.sessionAgents.map { agent in
            (
                Choice(AIChoice.cli(agent).id, agent.displayName),
                everywhere.contains(agent) || sessionAvailability?[agent] != nil ? nil : [SettingsPlatform.mac] as [SettingsPlatform]?
            )
        }
        let services = Provider.allCases.filter { offered.contains($0) || $0 == config.provider }.map { provider in
            (
                Choice(provider.rawValue, UIText.name(provider)),
                provider == .hosted && hosted == nil || provider == .apple ? [SettingsPlatform.mac] : nil
            )
        }
        return withStatus(clis + services)
    }

    private func withStatus(_ choices: [(Choice, [SettingsPlatform]?)]) -> [(Choice, [SettingsPlatform]?)] {
        guard let sessionAvailability else { return choices }
        let facts = aiFacts(sessionAvailability)
        return choices.map { choice, platforms in
            guard on(platforms), let ai = choice.value.string.flatMap(AIChoice.init(id:)) else { return (choice, platforms) }
            var shown = choice
            shown.label = ai.name
            shown.note = facts.status(ai, config: config).text
            return (shown, platforms)
        }
    }

    func aiFacts(_ sessions: [SessionAgent: ClaudeSession.Availability]) -> AIFacts {
        let keyed: [Provider] = [.anthropic, .gemini, .openai]
        let keys = keyed.map { ($0, KeyState(keySource($0).sent(by: $0, in: config), ending: nil)) }
        return AIFacts(
            sessions: sessions, keys: Dictionary(uniqueKeysWithValues: keys), hostedSignedIn: keySource(.hosted) != .none,
            awsProfiles: AWSCredentialResolver.shared.requestProfiles())
    }
}
