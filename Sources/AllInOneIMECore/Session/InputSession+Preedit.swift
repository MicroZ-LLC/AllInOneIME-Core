import Foundation

extension InputSession {
    func left(_ event: SessionEvent) {
        defer { followBefore() }
        if case .pointerDown = event {
            autoLanguageClicked()
            services.keptResults.clickedElsewhere()
        }
        if keptDraft != nil {
            if case .pointerDown = event { return }
            return dropKeptDraft()
        }
        autocompleteLeft(.ignored)
        caretPanelsHide()
        if case .cancel = event { return perform(composer.appTookMarkedText()) }
        if case .pointerDown = event { perform(composer.leaveField(.pointer)) } else { perform(composer.leaveField()) }
        suggestionsClicked()
    }

    func followPreedit() {
        followResult(outputs)
        agentResultMakesWay()
        guard keptDraft == nil, SessionText.panelInput(composer) != preeditShown else { return }
        showPanel()
    }

    func panelTold(_ panel: PanelModel?) -> PanelModel? {
        preeditShown = SessionText.panelInput(composer)
        composer.panelShown(panel != nil && composer.wantsPanel && !clipboard.shown)
        waitForOneAtList()
        return panel
    }

    public func panelUp() -> PanelModel? { withPreedit(shownPanel()) }

    func withPreedit(_ panel: PanelModel?) -> PanelModel? {
        guard keptDraft == nil else { return nil }
        guard let input = SessionText.panelInput(composer), !clipboard.shown else { return panel }
        var panel = panel ?? (composer.allWordsPicked ? panelPresenter().model(for: composer) : PanelModel(detail: notice))
        if panel.input == nil { panel.input = input }
        return panel
    }

    private func waitForOneAtList() {
        guard let id = composer.waitToOpenOneAtList() else { return }
        emit(.startTimer(.oneAtPause(id), after: OneAtList.pause))
    }
}
