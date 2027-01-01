import AllInOneIMECore
import Foundation

struct ClipboardPasting {
    static let passes: TimeInterval = 1

    var asked: (id: Int, version: UInt32?)?
    var version: UInt32?
    var text: String?
    var image: (number: Int, focus: UInt32) = (0, 0)
    var passesUntil: TimeInterval = 0
    var byPasteKey = false
    var passedOn = false
    var picks = false
    var keysFollow = false

    mutating func takePassedOn() -> Bool {
        defer { (byPasteKey, passedOn) = (false, false) }
        return passedOn
    }
}

extension ComposerSession {
    public var clipboardShown: Bool { input.clipboardShown }

    public func pasteImageNow(_ paste: Int) {
        whenAlive { [self] in
            guard isFocused, pasting.image == (paste, focusSerial), !field.secure else { return }
            _ = pastesItself()
        }
    }

    func clipboardMayOpen(_ event: KeyEvent) {
        pasting.byPasteKey = input.isPasteAnywhere(event)
        guard pasting.byPasteKey else { return }
        input.clipboardPanelAllowed = peer.trusted && host.ownsForeground(peer)
    }

    func watchClipboard() {
        input.services.pastesInTerminal = { [weak self] in self.map { !$0.pasting.keysFollow && $0.host.pastesLines(in: $0) } ?? false }
        input.services.clipboardHistory.clipboardIsAsShown = { [weak self] in self?.clipboardIsAsShown ?? false }
    }

    var clipboardActive: Bool { clipboardShown || input.clipboardReading }

    static func withoutHeldControl(_ event: KeyEvent) -> KeyEvent {
        guard event.modifiers.contains(.control) else { return event }
        switch event.key {
        case .arrow, .enter, .keypadEnter, .tab, .escape: break
        default: return event
        }
        var event = event
        event.modifiers.subtract([.control, .leftControl, .rightControl])
        return event
    }

    func clipboardForgotten() {
        if !clipboardActive { (pasting.asked, pasting.version, pasting.text) = (nil, nil, nil) }
    }

    func isOwnPaste(_ event: KeyEvent) -> Bool {
        guard input.isPasteAnywhere(event), ProcessInfo.processInfo.systemUptime < pasting.passesUntil else { return false }
        pasting.passesUntil = 0
        return true
    }

    func readsClipboard(_ id: Int) {
        if id < 0 { pasting.asked = (id, host.clipboardVersion()) }
        host.readClipboard(id: id, in: self)
    }

    public func clipboardRead(_ content: ClipboardContent, id: Int) {
        whenAlive { [self] in
            if let asked = pasting.asked, asked.id == id {
                (pasting.asked, pasting.version) = (nil, asked.version)
                if case let .text(text) = content, ClipboardHistoryItem.keeps(text) { pasting.text = text } else { pasting.text = nil }
            }
            deliver(.clipboard(content, id: id))
            clipboardForgotten()
        }
    }

    func pastesPicked(_ text: String) -> Bool {
        guard pasting.picks, !pasting.keysFollow, text == pasting.text, clipboardIsAsShown, !host.runsWhatIsTyped(self) else {
            return false
        }
        return pastesItself()
    }

    func passesPasteKey() {
        if pasting.byPasteKey, !host.pastesWithAnotherKey(self) {
            pasting.passedOn = true
        } else if pasting.byPasteKey || clipboardIsAsShown {
            _ = pastesItself()
        } else {
            host.perform(.notice(composer.messages.nothingToPaste), in: self)
        }
    }

    func pastesImage(_ id: String) {
        pasting.image = (pasting.image.number + 1, focusSerial)
        host.pasteImage(id: id, paste: pasting.image.number, in: self)
    }

    private func pastesItself() -> Bool {
        pasting.passesUntil = host.pastesWithAnotherKey(self) ? 0 : ProcessInfo.processInfo.systemUptime + ClipboardPasting.passes
        if host.pressPaste(in: self) { return true }
        pasting.passesUntil = 0
        return false
    }

    private var clipboardIsAsShown: Bool {
        guard let version = pasting.version else { return false }
        return host.clipboardVersion() == version
    }
}
