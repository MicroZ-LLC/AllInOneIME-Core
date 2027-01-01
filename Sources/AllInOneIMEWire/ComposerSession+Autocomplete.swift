import AllInOneIMECore
import Foundation

struct Suggesting {
    var line: AutocompleteLine?
    var text: String?
    var up = false
    var offers = false
    var confirming = 0
    var turn = 0
    var reading: Int?
    var asked: UInt32?
    var wordsAsked: (ask: UInt32, id: Int)?

    static let looks: [TimeInterval] = [0.015, 0.02, 0.03, 0.05, 0.08, 0.12]
}

extension ComposerSession {
    public var ghost: String? { suggesting.up ? suggesting.text : nil }

    public var ghostIsOffer: Bool { suggesting.up && suggesting.offers }

    public func autocompleteSettingsChanged() {
        whenAlive { [self] in
            guard let line = suggesting.line else { return }
            send(autocompleteActions(line.settingsChanged()))
        }
    }

    public func autocompleteReceived(_ event: SessionEvent) {
        whenAlive { [self] in
            guard let line = suggesting.line else { return }
            send(autocompleteActions(line.received(event), asksNow: true))
        }
    }

    public func ghostNotShown() {
        whenAlive { [self] in send(autocompleteLeft()) }
    }

    func autocompleteFocused() -> [Output] {
        if suggesting.line == nil {
            suggesting.line = makeAutocomplete?(self)
            suggesting.line.map(rowsConnected)
        }
        guard let line = suggesting.line else { return [] }
        suggesting.turn += 1
        let app = field.app.isEmpty ? "win:" + field.process.lowercased() : field.app
        let info = FieldInfo(app: app, terminal: host.runsWhatIsTyped(self), secure: field.secure)
        let keepsNothing = field.keepsNothing || field.readOnly || !peer.trusted || textStaysHere
        return autocompleteActions(line.focus(info, keepsNothing: keepsNothing))
    }

    func autocompleteLeft() -> [Output] {
        guard let line = suggesting.line else { return [] }
        suggesting.turn += 1
        (suggesting.reading, suggesting.asked, suggesting.wordsAsked) = (nil, nil, nil)
        return autocompleteActions(line.leave() + (leaving ? line.rowsLeft() : line.rowsEnded()))
    }

    func autocompleteClosed() {
        suggesting.line?.close()
        let shown = suggesting.up
        suggesting = Suggesting()
        makeAutocomplete = nil
        if shown { host.ghostChanged(in: self) }
    }

    func autocompleteBeforeKey(_ event: KeyEvent) -> (handled: Bool, outputs: [Output]) {
        guard let line = suggesting.line else { return (false, []) }
        suggesting.turn += 1
        suggesting.reading = nil
        guard let field = autocompleteField() else { return (false, autocompleteLeft()) }
        let (handled, actions) = line.key(event, in: field, seen: suggesting.up)
        return (handled, autocompleteActions(actions))
    }

    func autocompleteAfterKey(_ event: KeyEvent, _ response: Composer.Response) -> [Output] {
        guard let line = suggesting.line else { return [] }
        guard composer.translateMode == nil else { return autocompleteLeft() }
        var inserted = ""
        for effect in response.effects {
            switch effect {
            case let .commit(text), let .commitAfterKey(text): inserted += text
            case .replaceSelection, .typeOut: return autocompleteLeft()
            default: break
            }
        }
        if !response.handled, event.modifiers.isDisjoint(with: [.command, .control]), let text = event.printableText { inserted += text }
        let outputs = autocompleteActions(line.typed(event, handled: response.handled, inserted: inserted, composing: composer.isComposing))
        return outputs + (panelShown && composer.coding && composer.codeWord == nil ? panelNow() : [])
    }

    func autocompleteCaretMoved() {
        guard suggesting.up || rowsShown else { return }
        lookAtField()
    }

    func autocompleteRead(_ context: WireContext?, answering ask: UInt32) {
        guard !wordsRead(context, answering: ask), ask == suggesting.asked, let line = suggesting.line else { return }
        suggesting.asked = nil
        let field = context.flatMap { _ in autocompleteField() }
        if let id = suggesting.reading {
            suggesting.reading = nil
            return send(autocompleteActions(line.read(field, id: id), confirmed: true))
        }
        if rowsShown, let field, !line.rowsStand(in: field) { send(rowsEnded()) }
        guard suggesting.text != nil else { return }
        switch field.map(line.standing) {
        case .here?: send(autocompleteStands())
        case .notYet?: lookAgain()
        case .elsewhere?, nil: send(autocompleteLeft())
        }
    }

    func autocompleteField() -> AutocompleteLine.Field? {
        guard let context, !field.keepsNothing else { return nil }
        return AutocompleteLine.Field(
            before: context.before, after: context.after, selection: context.selection,
            selects: !context.selText.isEmpty)
    }

    private func autocompleteStands() -> [Output] {
        suggesting.confirming = 0
        suggesting.up = true
        host.ghostChanged(in: self)
        return tellPanel(true)
    }

    private func lookAgain() {
        guard suggesting.confirming < Suggesting.looks.count else { return send(autocompleteLeft()) }
        let (turn, wait) = (suggesting.turn, Suggesting.looks[suggesting.confirming])
        suggesting.confirming += 1
        host.later(wait) { [weak self] in
            self?.whenAlive { [weak self] in
                guard let self, suggesting.turn == turn else { return }
                lookAtField()
            }
        }
    }

    private func lookAtField() {
        suggesting.asked = askField()
    }

    private func suggested(_ text: String, offers: Bool, confirmed: Bool, asksNow: Bool) -> [Output] {
        (suggesting.text, suggesting.offers, suggesting.confirming) = (text, offers, 0)
        if confirmed || asksNow && suggesting.up { return autocompleteStands() }
        if asksNow { lookAtField() } else { lookAgain() }
        return []
    }

    func autocompleteActions(_ actions: [AutocompleteLine.Action], confirmed: Bool = false, asksNow: Bool = false) -> [Output] {
        var outputs: [Output] = []
        for action in actions {
            switch action {
            case let .show(text):
                outputs += suggested(text, offers: false, confirmed: confirmed, asksNow: asksNow)
            case let .offer(text):
                outputs += suggested(text, offers: true, confirmed: confirmed, asksNow: asksNow)
            case .hide:
                suggesting.text = nil
                guard suggesting.up else { continue }
                suggesting.up = false
                host.ghostChanged(in: self)
                let typed = composer.wantsPanel || SessionText.panelInput(composer) != nil
                outputs += tellPanel(typed || clipboardShown || rowsShown || showsTranslateChip)
            case let .put(text):
                outputs += put(text)
            case let .read(id) where id < 0:
                suggesting.wordsAsked = askField().map { ($0, id) }
            case let .read(id):
                suggesting.reading = id
                suggesting.confirming = 0
                lookAgain()
            case let .wait(token, seconds):
                host.later(seconds) { [weak self] in self?.autocompleteReceived(.timer(.autocomplete(token))) }
            case let .notice(text):
                host.perform(.notice(text), in: self)
            }
        }
        return outputs + rowActions()
    }
}
