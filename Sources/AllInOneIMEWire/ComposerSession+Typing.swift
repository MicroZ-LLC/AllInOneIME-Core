import AllInOneIMECore
import Foundation

extension ComposerSession {
    func typingFocused() {
        let place = host.learnedHabits.map { learned in
            FieldTyping.Place(
                app: field.app.isEmpty ? nil : field.app, field: host.learningField(in: self), program: "win:" + field.process,
                learned: learned, config: { [host] in host.typingConfig })
        }
        typing.focused(field.secure ? nil : place)
    }

    func typingLeft() {
        host.typedInEnglish(typing.left(), in: self)
    }

    func typingBeforeKey(_ key: KeyEvent, _ now: WireContext?) -> String? {
        if hintShown {
            hintShown = false
            host.endNotice(in: self)
        }
        return typing.beforeKey(key, before: now?.before, caret: now?.selection?.lowerBound, selects: now?.selText.isEmpty == false)
    }

    func typingAfterKey(_ key: KeyEvent, _ response: Composer.Response, learned: String?) {
        let typed = response.handled || !key.modifiers.isDisjoint(with: [.command, .control]) ? "" : key.printableText ?? ""
        tell(typing.afterKey(key, handled: response.handled, inserted: committed(response.effects) + typed))
        if let learned { host.perform(.notice(learned), in: self) }
        host.followed(in: self)
    }

    func typingFollows(_ effects: [Composer.Effect], from origin: Origin) {
        let inserted = committed(effects)
        if origin == .click, !inserted.isEmpty { return tell(typing.picked(inserted)) }
        if effects.contains(where: Self.writes) { typing.ourInsertCame() }
    }

    func inputSwitched(from before: Input) {
        let switched = typing.switched(from: before)
        host.typedInEnglish(switched.words, in: self)
        guard let hint = switched.hintAfter else { return }
        host.later(hint.seconds) { [weak self] in
            self?.whenAlive { [weak self] in self?.hintDue(hint.token) }
        }
    }

    private func hintDue(_ token: Int) {
        guard isFocused, !field.secure, !textStaysHere, !panelShown, let hint = typing.hintDue(token, key: .shift) else { return }
        hintShown = true
        host.perform(.notice(hint), in: self)
    }

    private func tell(_ told: FieldTyping.Told) {
        host.typedInEnglish(told.words, in: self)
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
