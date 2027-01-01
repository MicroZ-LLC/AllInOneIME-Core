import AllInOneIMECore
import Foundation

extension ComposerSession {
    public var clipboardShown: Bool { clipboardList?.shown ?? false }

    public func clipboardPanel() -> PanelModel? { clipboardList?.panel(beside: composer) }

    public func clipboardReceived(_ event: SessionEvent) {
        whenAlive { [self] in
            guard let list = clipboardList else { return }
            if case let .clipboard(content, id) = event {
                let asked = clipboardAsked?.id == id ? clipboardAsked : nil
                clipboardNow = if asked != nil, case let .text(text) = content, ClipboardHistoryItem.keeps(text) { text } else { nil }
                clipboardVersion = asked?.version
            }
            send(clipboardActions(list.received(event), from: .async))
        }
    }

    public func scroll(by steps: Int) {
        whenAlive { [self] in
            guard let list = clipboardList, list.shown else {
                if !rowsScrolled(steps) { run(from: .click) { $0.wheel(by: steps) } }
                return
            }
            send(clipboardActions(list.scroll(steps), from: .click))
        }
    }

    public func pasteImageNow(_ paste: Int) {
        whenAlive { [self] in
            guard isFocused, imagePaste == (paste, focusSerial), !field.secure else { return }
            _ = pastesItself()
        }
    }

    private func pastesItself() -> Bool {
        pastePassesUntil = host.pastesWithAnotherKey(self) ? 0 : ProcessInfo.processInfo.systemUptime + Self.pastePasses
        if host.pressPaste(in: self) { return true }
        pastePassesUntil = 0
        return false
    }

    private static let pastePasses: TimeInterval = 1

    private func isOwnPaste(_ event: KeyEvent) -> Bool {
        guard ClipboardList.opens(event), ProcessInfo.processInfo.systemUptime < pastePassesUntil else { return false }
        pastePassesUntil = 0
        return true
    }

    func clipboardPicked(_ row: Int) -> Bool {
        guard let list = clipboardList, list.shown else { return false }
        send(clipboardActions(list.pick(row), from: .click))
        return true
    }

    func clipboardLeft() -> [Output] {
        guard let list = clipboardList, list.active else { return [] }
        return clipboardActions(list.hide(), from: .async)
    }

    func clipboardKey(_ event: KeyEvent) -> (handled: Bool?, outputs: [Output]) {
        if isOwnPaste(event) { return (false, []) }
        guard clipboardList?.active == true || clipboardOpens(event) else { return (nil, []) }
        if clipboardList == nil { clipboardList = makeClipboardList?(self) }
        guard let list = clipboardList else { return (nil, []) }
        let response = list.key(event, inCommand: clipboardGoesInCommand, appTakesKeys: composer.appTakesKeysAfterInsert)
        guard let handled = response.handled else { return (nil, clipboardActions(response.actions, from: .key)) }
        let taken = map(composer.secureInputTookKey(event), from: .key)
        let outputs = taken + clipboardActions(response.actions, from: .key)
        return (handled || pastesAgainWithAnotherKey(event), outputs)
    }

    func clipboardModifiers(_ change: ModifierChange) -> [Output]? {
        guard let actions = clipboardList?.modifiers(change) else { return nil }
        composer.modifierChangesMissed()
        return clipboardActions(actions, from: .key)
    }

    private func clipboardHandedOn(_ event: KeyEvent, from origin: Origin) -> [Output] {
        let response = composer.handleKeyDown(event)
        let outputs = map(response.effects, from: origin)
        guard !response.handled, let text = event.printableText else { return outputs }
        return outputs + put(text)
    }

    private func pastesAgainWithAnotherKey(_ event: KeyEvent) -> Bool {
        ClipboardList.opens(event) && !event.isRepeat && host.pastesWithAnotherKey(self) && pastesItself()
    }

    private var clipboardGoesInCommand: Bool { composer.takesPasteAnywhere || composer.takesFollowUpPaste }

    private func clipboardOpens(_ event: KeyEvent) -> Bool {
        ClipboardList.opens(event) && peer.trusted && host.ownsForeground(peer) && (clipboardGoesInCommand || !composer.isComposing)
            && host.offersClipboardList(in: self)
    }

    private func clipboardActions(_ actions: [ClipboardList.Action], from origin: Origin) -> [Output] {
        var outputs: [Output] = []
        let typedOn = actions.contains { if case .key = $0 { true } else { false } }
        for action in actions {
            if Self.pastes(action) { host.pasted(in: self) }
            switch action {
            case let .read(id):
                clipboardAsked = (id, host.clipboardVersion())
                host.readClipboardList(id: id, in: self)
            case let .put(text):
                outputs += clipboardPut(text, typedOn: typedOn, from: origin)
            case let .putImage(id):
                outputs += clipboardPutImage(id, from: origin)
            case .pasteIntoApp:
                guard clipboardIsAsShown else {
                    guard peer.trusted, host.offersClipboardList(in: self) else { continue }
                    outputs += clipboardActions(clipboardList?.opensAgain(inCommand: clipboardGoesInCommand) ?? [], from: origin)
                    continue
                }
                host.pasted(in: self)
                if clipboardGoesInCommand, let effects = composer.pasteAnywhere(nil) {
                    outputs += map(effects, from: origin)
                } else {
                    _ = pastesItself()
                }
            case .pasteItself:
                outputs += map(composer.pasteAnywhere(nil) ?? [], from: origin)
            case let .notice(text):
                host.perform(.notice(text), in: self)
            case let .key(event):
                outputs += clipboardHandedOn(event, from: origin)
            case .redraw:
                break
            }
        }
        if clipboardList?.active != true { (clipboardNow, clipboardAsked, clipboardVersion) = (nil, nil, nil) }
        return actions.contains(.redraw) ? outputs + panelNow() : outputs
    }

    private static func pastes(_ action: ClipboardList.Action) -> Bool {
        switch action {
        case .put, .putImage, .pasteItself: true
        case .pasteIntoApp, .read, .notice, .key, .redraw: false
        }
    }

    private func clipboardPutImage(_ id: String, from origin: Origin) -> [Output] {
        guard clipboardGoesInCommand, let effects = composer.pasteAnywhere(nil) else {
            imagePaste = (imagePaste.number + 1, focusSerial)
            host.pasteImage(id: id, paste: imagePaste.number, in: self)
            return []
        }
        return effects.flatMap { effect -> [Output] in
            guard case let .readClipboard(paste) = effect else { return map([effect], from: origin) }
            host.readKeptImage(id: id, paste: paste, in: self)
            return []
        }
    }

    private var clipboardIsAsShown: Bool {
        guard let clipboardVersion else { return false }
        return host.clipboardVersion() == clipboardVersion
    }

    private func clipboardPut(_ text: String, typedOn: Bool, from origin: Origin) -> [Output] {
        if clipboardGoesInCommand, let effects = composer.pasteAnywhere(.text(text)) { return map(effects, from: origin) }
        if host.runsWhatIsTyped(self) {
            return typedOn && Composer.actsInTerminal(text) ? [.commit(text: Composer.oneLine(text))] : put(text)
        }
        return !typedOn && text == clipboardNow && clipboardIsAsShown && pastesItself() ? [] : [.commit(text: text)]
    }
}
