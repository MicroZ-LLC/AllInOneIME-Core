import Foundation

extension Composer {
    public func wheel(by steps: Int) -> [Effect] {
        guard steps != 0 else { return [] }
        if oneAt != nil && !oneAtTypesWords || paletteQuery != nil && !paletteMatches.isEmpty { return scrollPalette(by: steps) }
        let page = steps > 0 ? 1 : -1
        if engineState.isComposing, !engineState.candidates.isEmpty { return turnCandidatesPage(by: page) }
        if recipientQuery != nil, !currentRecipients.isEmpty {
            guard ListPage.turns(currentRecipients.count) else { return [] }
            return recipients.turnPage(by: page) ? [.showPanel] : []
        }
        if let items = currentList?.items, !items.isEmpty {
            guard ListPage.turns(items.count) else { return [] }
            return lists.turnPage(by: page, allowed: \.valid) ? [.showPanel] : []
        }
        let live = currentLiveResults
        if !live.isEmpty {
            guard ListPage.turns(live.count) else { return [] }
            return self.live.turnPage(by: page) ? [.showPanel] : []
        }
        if choicesArePaged { return turnChoicesPage(by: page) }
        return []
    }

    public func scrollPalette(by steps: Int) -> [Effect] {
        if oneAt != nil { return scrollOneAt(by: steps) }
        guard paletteQuery != nil, steps != 0, !paletteMatches.isEmpty else { return [] }
        let count = paletteMatches.count
        let target = min(max(paletteHighlighted.saturatingAdding(steps), 0), count - 1)
        movePaletteHighlight(by: target - paletteHighlighted)
        return [.showPanel]
    }

    private func turnCandidatesPage(by page: Int) -> [Effect] {
        guard let engine, engine.language != .hindi,
            page > 0 ? !engineState.isLastPage : engineState.pageNumber > 0
        else { return [] }
        _ = engine.processKey(page > 0 ? RimeKey.pageDown : RimeKey.pageUp, mask: 0)
        engineState = engine.snapshot()
        return [.updateMarkedText, .showPanel]
    }
}
