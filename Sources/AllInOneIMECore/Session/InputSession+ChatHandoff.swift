import Foundation

extension InputSession {
    func settingsChanged() {
        let (target, places) = (composer.continueTarget, composer.handoffShown)
        settings(app: nil)
        suggestionsSettingsChanged()
        guard composer.isQuestionChat, composer.phase == .choosing,
            composer.continueTarget != target || composer.handoffShown != places
        else { return }
        showPanel()
    }

    func applyChatSettings(_ config: Config) {
        let converter = services.converter
        let installed = InstalledAgents(agent: services.agentInstalled, app: services.appInstalled)
        composer.offerPlaces(config, sessions: Set(converter.questionSessions.keys), installed: installed)
        composer.userGuidePath = converter.userGuideFile?.path
        let language = UIText.language
        if let made = chatMessages, made.language == language {
            composer.chatMessages = made.messages
        } else {
            let messages = Composer.ChatMessages.make(language: language)
            chatMessages = (language, messages)
            composer.chatMessages = messages
        }
    }

    func answer(of update: ConversionUpdate) -> PanelPresenter.Answer? {
        if update.answeredBy == .provider, let conversation = composer.questionConversation?.id {
            composer.providerAnswered = conversation
        }
        return update.answeredBy.map { PanelPresenter.Answer(by: $0, newConversation: update.newConversation, tokens: update.tokens) }
    }

    func handOff(_ prompt: String, to kind: AgentKind) {
        handOff(prompt, arguments: kind.terminalArguments(custom: agentCommand), name: kind.rawValue)
    }

    func handOff(_ prompt: String, arguments: [String]?, name: String) {
        guard let arguments else {
            log.error("@question: no command for the custom agent")
            return
        }
        do {
            try services.continueInAgent(arguments, prompt)
            log.notice("@question: conversation handed to \(name) (\(prompt.count) chars)")
        } catch {
            log.error("@question: could not start the terminal: \(type(of: error)), \(private: String(describing: error))")
            say(UIText.describe(error))
        }
    }
}
