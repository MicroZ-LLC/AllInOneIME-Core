import Foundation

package final class KeptResultFollower {
    package var said: () -> KeptResult.Said = { KeptResult.Said() }
    package lazy var isShown: () -> Bool = { [weak self] in self?.composer.isLevelTwo ?? false }
    package var reopened: (KeptResult.Said) -> Void = { _ in }

    private unowned let composer: Composer
    private let store: KeptResultStore
    private let now: () -> TimeInterval
    private var app: String?

    package init(
        composer: Composer, store: KeptResultStore, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        (self.composer, self.store, self.now) = (composer, store, now)
        composer.replyState.kept.summary = { [weak self] in self?.here?.summary }
        composer.replyState.kept.take = { [weak self] in
            guard let self, let kept = here else { return nil }
            reopened(kept.said)
            return kept.state
        }
    }

    package func beforeKey(in app: String?, element: Int) {
        guard !composer.isComposing else { return }
        self.app = app
        let apart = app.map { FieldPlace.tellsConversationsApart(nil, app: $0) } ?? false
        composer.replyState.kept.ticket = apart ? FieldTicket(element: element) : nil
    }

    package func forgetsTicket() { composer.replyState.kept.ticket = nil }

    package func forgets() { if !store.isEmpty { store.clear() } }

    package func follow() {
        if let ticket = composer.replyState.kept.ticket, let shown = composer.shownResult {
            keep(KeptResult(summary: shown.summary, state: shown.state, said: said()), ticket: ticket)
        } else if composer.replyState.kept.shown != nil, !composer.isLevelTwo {
            store.left(session: ObjectIdentifier(self), at: now(), inserted: nil)
            composer.replyState.kept.shown = nil
        }
    }

    private var here: KeptResult? {
        composer.replyState.kept.ticket.flatMap { store.result(in: $0, app: app, session: ObjectIdentifier(self), at: now()) }
    }

    private func keep(_ result: KeptResult, ticket: FieldTicket) {
        if let before = composer.replyState.kept.shown, before.clears != store.clears, before.result.state == result.state { return }
        composer.replyState.kept.shown = (result, store.clears)
        store.keep(result, ticket: ticket, app: app, session: ObjectIdentifier(self)) { [weak self] in self?.isShown() ?? false }
    }
}
