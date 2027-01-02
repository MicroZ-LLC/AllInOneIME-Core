import AllInOneIMECore
import Foundation

extension ComposerSession {
    public var ghost: String? { ghostShowing.up ? ghostShowing.text : nil }

    public var ghostIsOffer: Bool { ghostShowing.up && ghostShowing.offers }

    public func ghostNotShown() {
        whenAlive { [self] in
            guard let text = ghostShowing.text else { return }
            act(from: .async) { input.handle(.ghostNotShown(text)).outputs }
        }
    }

    func watchField() {
        input.services.buttonUsedWithin = { [weak self] _ in self?.ghostShowing.moved ?? false }
    }

    func ghostBeforeKey(_ event: KeyEvent, _ context: WireContext?) -> [Output] {
        var outputs: [Output] = []
        if ghostShowing.isWaiting, let text = ghostShowing.text, event.key == .tab || event.key == .escape {
            outputs = self.outputs { input.handle(.ghostNotShown(text)).outputs }
        }
        ghostShowing.keyComes(in: field.keepsNothing ? nil : context.map { FieldStanding($0) }, token: input.tokenInField)
        ghostShowing.source = .key
        return outputs
    }

    func ghostAfterKey(_ event: KeyEvent, _ response: SessionResponse, typed: String) {
        let put = response.outputs.compactMap { output -> String? in
            switch output {
            case let .commit(text), let .commitAfterKey(text): text
            default: nil
            }
        }.joined()
        ghostShowing.keyCame(inserting: put + typed, escapes: response.handled && event.key == .escape)
    }

    func ghostTold(_ text: String?, offers: Bool) -> [Output] {
        (ghostShowing.text, ghostShowing.looked) = (text, 0)
        guard text != nil else {
            guard ghostShowing.up else { return [] }
            ghostShowing.up = false
            host.ghostChanged(in: self)
            return tellPanel(input.shownPanel() != nil && !input.keepsDraft || showsTranslateChip)
        }
        ghostShowing.offers = offers
        switch ghostShowing.source {
        case .confirmed: return ghostStands()
        case .later where ghostShowing.up: return ghostStands()
        case .later: looksAtField()
        case .key: looksAgain()
        }
        return []
    }

    func ghostCaretMoved() {
        guard ghostShowing.up || input.suggestionsShown else { return }
        looksAtField()
    }

    func ghostPaused(_ then: @escaping @Sendable (ComposerSession) -> Void) {
        let turn = ghostShowing.turn
        host.later(GhostShowing.looks[0]) { [weak self] in
            self?.whenAlive { [weak self] in
                if let self, ghostShowing.turn == turn { then(self) }
            }
        }
    }

    private func ghostStands() -> [Output] {
        (ghostShowing.looked, ghostShowing.up) = (0, true)
        host.ghostChanged(in: self)
        return tellPanel(true)
    }

    private func looksAgain() {
        guard ghostShowing.looked < GhostShowing.looks.count else { return leavesField() }
        let (turn, wait) = (ghostShowing.turn, GhostShowing.looks[ghostShowing.looked])
        ghostShowing.looked += 1
        host.later(wait) { [weak self] in
            self?.whenAlive { [weak self] in
                if let self, ghostShowing.turn == turn { looksAtField() }
            }
        }
    }

    private func looksAtField() {
        let turn = ghostShowing.turn
        askField { [weak self] context in
            guard let self, ghostShowing.turn == turn else { return }
            looked(at: context.flatMap { self.field.keepsNothing ? nil : FieldStanding($0) })
        }
    }

    private func looked(at field: FieldStanding?) {
        if input.suggestionsShown, let field, !field.endsIn(input.tokenInField) {
            return ghostShowing.place(in: field) == .notYet ? looksAgain() : leavesField()
        }
        guard ghostShowing.text != nil else { return }
        switch field.map(ghostShowing.place) {
        case .here?: send(ghostStands())
        case .notYet?: looksAgain()
        case .elsewhere?, nil: leavesField()
        }
    }

    private func leavesField() {
        act(from: .async) { input.caretLeft() }
        ghostShowing.left()
    }
}
