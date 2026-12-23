import Foundation

extension InputSession {
    func settingsChanged() {
        let (target, places) = (composer.continueTarget, composer.handoffShown)
        settings(app: nil)
        suggestionsSettingsChanged()
        guard composer.isQuestionChat, composer.phase == .choosing,
              composer.continueTarget != target || composer.handoffShown != places else { return }
        showPanel()
    }

    func applyChatSettings(_ config: Config) {
        let installed = services.agentInstalled
        let choices = ChatHandoff.choices(config.questionContinueIn, picked: config.agent, installed: { installed($0, config.agentCommand) })
        let sessionAgent = config.questionSessionAgent
        composer.questionSession = sessionAgent.flatMap { services.converter.questionSessions[$0] } != nil
        composer.questionSessionAgent = sessionAgent ?? .claude
        composer.sessionAgentMissing = sessionAgent?.agentKind.map { !installed($0, config.agentCommand) } ?? false
        composer.handoffChoices = composer.questionSession ? ChatHandoff.withSession(choices, agent: sessionAgent ?? .claude) : choices
        composer.pickedAgent = installed(config.agent, config.agentCommand) ? config.agent : nil
        composer.providerContinue = providerContinue(config)
        composer.sessionContinue = sessionAgent.flatMap(ChatHandoff.maker(ofSession:)).map(continueDestination)
        composer.userGuidePath = services.converter.userGuideFile?.path
        let language = UIText.language
        if let made = chatMessages, made.language == language {
            composer.chatMessages = made.messages
        } else {
            let messages = Composer.ChatMessages.make(language: language)
            chatMessages = (language, messages)
            composer.chatMessages = messages
        }
    }

    private func continueDestination(_ maker: ChatHandoff.Maker) -> ChatHandoff.Destination {
        let installed = services.agentInstalled
        return ChatHandoff.continueDestination(maker, program: { installed(.custom, [$0]) }, app: services.appInstalled)
    }

    private func providerContinue(_ config: Config) -> ChatHandoff.Destination? {
        if let maker = ChatHandoff.maker(of: config) { return continueDestination(maker) }
        let (installed, app) = (services.agentInstalled, services.appInstalled)
        guard config.questionContinueIn == nil else { return nil }
        return ChatHandoff.installedDestination(picked: config.agent, agent: { installed($0, config.agentCommand) },
                                                program: { installed(.custom, [$0]) }, app: app)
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
