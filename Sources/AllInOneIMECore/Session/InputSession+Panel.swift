import Foundation

extension InputSession {
    public func panelPresenter() -> PanelPresenter {
        let config = services.loadSettings()
        let jargon = services.jargon
        return PanelPresenter(
            config: config, language: UIText.language, app: field.app, notice: notice, elapsed: lastElapsed,
            fromCache: lastFromCache, hidden: lastHidden, shortened: lastShortened, note: lastNote,
            answer: lastAnswer, agent: agent,
            agentCommand: agentCommand, jargon: { jargon(config) }, scriptStatus: services.scriptStatus,
            chip: services.translateChip, weekStats: { [weekStats = services.weekStats] in weekStats.snapshot(for: .current) })
    }

    func textSelected(_ selected: ChatTextSelection?) {
        guard let selected else { return perform(composer.clearChatSelection()) }
        perform(composer.selectChatText(row: selected.row, range: selected.range, text: selected.text))
    }

    func handleKeyDownDrawingChatSelection(_ key: KeyEvent) -> Composer.Response {
        composer.handleKeyDownDrawingChatSelection(key)
    }

    func dropStaleChatSelection() {
        guard composer.chatSelection != nil, panelModel().chat?.selection == nil else { return }
        _ = composer.clearChatSelection()
    }
}

extension Composer {
    public func handleKeyDownDrawingChatSelection(_ key: KeyEvent) -> Response {
        let selected = chatSelected
        var response = handleKeyDown(key)
        guard chatSelected != selected, !response.effects.contains(where: \.drawsPanel) else { return response }
        response.effects.append(.showPanel)
        return response
    }
}

extension Composer.Effect {
    fileprivate var drawsPanel: Bool {
        switch self {
        case .showPanel, .hidePanel, .notice: true
        default: false
        }
    }
}
