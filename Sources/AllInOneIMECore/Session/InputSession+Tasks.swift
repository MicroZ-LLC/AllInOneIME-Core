extension InputSession {
    func listAgents(_ id: Int) {
        let (returns, spots) = (services.agentReturns(), services.agentSpots())
        if let last = services.lastAgents(), !last.isEmpty {
            perform(composer.receiveSearch(SessionTasks.agentRows(last, returns: returns, spots: spots), id: id, ahead: true))
        }
        tasks.listAgents(id: id, returns: returns, spots: spots, with: services.listAgents)
    }
}
