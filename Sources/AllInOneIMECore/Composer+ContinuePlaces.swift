import Foundation

public struct InstalledAgents {
    public var agent: (AgentKind, _ custom: [String]) -> Bool
    public var app: (_ bundleID: String) -> Bool

    public init(agent: @escaping (AgentKind, _ custom: [String]) -> Bool, app: @escaping (_ bundleID: String) -> Bool) {
        (self.agent, self.app) = (agent, app)
    }

    fileprivate func program(_ name: String) -> Bool { agent(.custom, [name]) }

    fileprivate func destination(_ maker: ChatHandoff.Maker) -> ChatHandoff.Destination {
        ChatHandoff.continueDestination(maker, program: program, app: app)
    }

    fileprivate func providersDestination(_ config: Config) -> ChatHandoff.Destination? {
        if let maker = ChatHandoff.maker(of: config) { return destination(maker) }
        guard config.questionContinueIn == nil else { return nil }
        return ChatHandoff.installedDestination(
            picked: config.agent, agent: { agent($0, config.agentCommand) }, program: program, app: app)
    }
}

extension Composer {
    public func offerPlaces(_ config: Config, sessions: Set<SessionAgent>, installed: InstalledAgents) {
        func isThere(_ kind: AgentKind) -> Bool { installed.agent(kind, config.agentCommand) }
        let answers = config.questionSessionAgent
        let choices = ChatHandoff.choices(config.questionContinueIn, picked: config.agent, installed: isThere)
        questionSession = answers.map(sessions.contains) ?? false
        questionSessionAgent = answers ?? .claude
        sessionAgentMissing = answers?.agentKind.map { !isThere($0) } ?? false
        handoffChoices = questionSession ? ChatHandoff.withSession(choices, agent: questionSessionAgent) : choices
        pickedAgent = isThere(config.agent) ? config.agent : nil
        providerContinue = installed.providersDestination(config)
        sessionContinue = answers.flatMap(ChatHandoff.maker(ofSession:)).map(installed.destination)
    }
}
