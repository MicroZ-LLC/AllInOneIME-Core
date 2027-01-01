import AllInOneIMECore
import Foundation

extension ComposerSession {
    func makeKeptResult() -> KeptResultFollower? {
        guard let store = host.keptResults else { return nil }
        let kept = KeptResultFollower(composer: composer, store: store)
        kept.isShown = { true }
        kept.said = { [weak self] in self.map { $0.host.resultSaid(in: $0) } ?? KeptResult.Said() }
        kept.reopened = { [weak self] said in
            if let self { host.resultReopened(said, in: self) }
        }
        return kept
    }

    private var element: Int {
        var hasher = Hasher()
        hasher.combine(peer.pid)
        hasher.combine(thread)
        hasher.combine(sid)
        return hasher.finalize()
    }

    func typingFocused() {
        inputMode.told = nil
        let place = host.learnedHabits.map { learned in
            FieldTyping.Place(
                app: field.app.isEmpty ? nil : field.app, field: host.learningField(in: self), program: "win:" + field.process,
                learned: learned, config: { [host] in host.typingConfig })
        }
        typing.focused(field.secure ? nil : place, learns: !field.keepsNothing)
        if typingUnsure != nil { host.later(0) { [weak self] in self?.whenAlive { [weak self] in self?.typingAsksAgain() } } }
    }

    func typingLeft() {
        host.typedInEnglish(worthLearning(typing.left()), in: self)
    }

    func typingBeforeKey(_ key: KeyEvent, _ now: WireContext?) -> String? {
        keptResult?.beforeKey(in: textStaysHere || field.keepsNothing ? nil : field.app, element: element)
        if hintShown {
            hintShown = false
            host.endNotice(in: self)
        }
        return typing.beforeKey(key, before: now?.before, caret: now?.selection?.lowerBound, selects: now?.selText.isEmpty == false)
    }

    func typingAfterKey(_ key: KeyEvent, _ response: Composer.Response, learned: String?) {
        let typed = response.handled || !key.modifiers.isDisjoint(with: [.command, .control]) ? "" : key.printableText ?? ""
        if !typed.isEmpty, composer.engine != nil, !field.keepsNothing { host.typed(typed, in: self) }
        let inserted = committed(response.effects) + typed
        tell(typing.afterKey(key, handled: response.handled, inserted: inserted))
        conversationAfterKey(key, handled: response.handled, inserted: !inserted.isEmpty)
        if let learned { host.perform(.notice(learned), in: self) }
        keptResult?.follow()
        if peer.trusted, typedInForeground { host.followed(in: self) }
    }

    func typingFollows(_ effects: [Composer.Effect], from origin: Origin) {
        keptResult?.follow()
        let inserted = committed(effects)
        if origin == .click, !inserted.isEmpty { return tell(typing.picked(inserted)) }
        if effects.contains(where: Self.writes) { typing.ourInsertCame() }
    }

    func inputSwitched(from before: Input) {
        conversationSwitched()
        let switched = typing.switched(from: before)
        host.typedInEnglish(worthLearning(switched.words), in: self)
        guard let hint = switched.hintAfter else { return }
        host.later(hint.seconds) { [weak self] in
            self?.whenAlive { [weak self] in self?.hintDue(hint.token) }
        }
    }

    private func hintDue(_ token: Int) {
        guard isFocused, !field.secure, !textStaysHere, !panelShown, let hint = typing.hintDue(token, key: host.typingConfig.switchKey)
        else { return }
        hintShown = true
        host.perform(.notice(hint), in: self)
    }

    private func tell(_ told: FieldTyping.Told) {
        host.typedInEnglish(worthLearning(told.words), in: self)
        if let notice = told.notice { host.perform(.notice(notice), in: self) }
    }

    private func committed(_ effects: [Composer.Effect]) -> String {
        effects.compactMap { effect -> String? in
            switch effect {
            case let .commit(text), let .commitAfterKey(text): return intoField(text)
            default: return nil
            }
        }.joined()
    }

    private static func writes(_ effect: Composer.Effect) -> Bool {
        switch effect {
        case .commit, .commitAfterKey, .replaceSelection, .typeOut: return true
        default: return false
        }
    }
}
