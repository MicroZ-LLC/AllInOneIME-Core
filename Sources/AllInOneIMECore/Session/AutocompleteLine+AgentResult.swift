extension AutocompleteLine {
    public var agentResultShown: Bool { session.agentResultShown }

    public func showAgentResult(_ result: AgentResult) -> [Action] { actions(session.showAgentResult(result)) }

    public func hideAgentResult() -> [Action] { collect { session.agentResultHide() } }

    public func agentResultTakesKey(_ event: KeyEvent) -> (handled: Bool, actions: [Action])? {
        guard session.agentResultShown else { return nil }
        var taken: Bool?
        let actions = collect { taken = session.agentResultTakesKey(event) }
        return (taken ?? false, actions)
    }
}
