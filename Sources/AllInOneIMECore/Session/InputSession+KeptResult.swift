import Foundation

extension InputSession {
    public func fieldTold(_ ticket: FieldTicket?) -> [SessionOutput] {
        collect {
            connectKeptResult()
            let before = composer.oneAt == nil ? [] : composer.oneAtRows.map(\.id)
            composer.replyState.kept.ticket = composer.isComposing ? ticket : nil
            if composer.oneAt != nil, composer.oneAtRows.map(\.id) != before { showPanel() }
        }
    }

    private func connectKeptResult() {
        composer.replyState.kept.summary = { [weak self] in self?.keptHere()?.summary }
        composer.replyState.kept.take = { [weak self] in self?.takeKept() }
    }

    private func keptHere() -> KeptResult? {
        guard let ticket = composer.replyState.kept.ticket else { return nil }
        return services.keptResults.result(in: ticket, app: app, session: ObjectIdentifier(self), at: services.uptime())
    }

    private func takeKept() -> Composer.ResultState? {
        guard let kept = keptHere() else { return nil }
        let said = kept.said
        (lastElapsed, lastFromCache, lastHidden) = (said.elapsed, said.fromCache, said.hidden)
        (lastShortened, lastNote, lastAnswer) = (said.shortened, said.note, said.answer)
        return kept.state
    }

    func followResult(_ outputs: [SessionOutput]) {
        let store = services.keptResults
        if nothingLeavesDevice(), !store.isEmpty { store.clear() }
        if !nothingLeavesDevice(), let ticket = composer.replyState.kept.ticket, let shown = composer.shownResult {
            keep(shown.summary, shown.state, ticket: ticket)
        } else if composer.replyState.kept.shown != nil, !composer.isLevelTwo {
            store.left(session: ObjectIdentifier(self), at: services.uptime(), inserted: Self.insertedLength(outputs))
            composer.replyState.kept.shown = nil
        }
        if !composer.isComposing { composer.replyState.kept.ticket = nil }
    }

    private func keep(_ summary: KeptResult.Summary, _ state: Composer.ResultState, ticket: FieldTicket) {
        let store = services.keptResults
        let said = KeptResult.Said(elapsed: lastElapsed, fromCache: lastFromCache, hidden: lastHidden,
                                   shortened: lastShortened, note: lastNote, answer: lastAnswer)
        let result = KeptResult(summary: summary, state: state, said: said)
        if let before = composer.replyState.kept.shown, before.clears != store.clears, before.result.state == state { return }
        composer.replyState.kept.shown = (result, store.clears)
        store.keep(result, ticket: ticket, app: app, session: ObjectIdentifier(self)) { [weak self] in
            self?.composer.isLevelTwo ?? false
        }
    }

    private static func insertedLength(_ outputs: [SessionOutput]) -> Int? {
        let inserted = outputs.compactMap { output -> String? in
            switch output {
            case let .commit(text), let .commitAfterKey(text), let .typeOut(text): return text
            case let .replace(text, _): return text
            default: return nil
            }
        }
        return inserted.isEmpty ? nil : inserted.joined().utf16.count
    }
}
