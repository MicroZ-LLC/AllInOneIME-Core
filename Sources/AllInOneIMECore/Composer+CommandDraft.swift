import Foundation

extension Composer {
    public var isLatinDraft: Bool { !draft.isEmpty && !draft.containsHan }

    public var isCommandDraft: Bool { !isLevelTwo && draftCommand != nil }

    var dropsCommandDraft: Bool { isCommandDraft && draftCommand?.kind != .note }

    var leavesNothing: Bool { isLevelTwo || dropsCommandDraft }

    public var pastesIntoCommand: Bool { isCommandDraft && takesPasteAnywhere }

    var textBeforeTyping: String? {
        guard isLevelTwo else { return String(beforeCursor) }
        guard typesRefine else { return nil }
        return String(refineText.prefix(refineEditor.selection?.lowerBound ?? refineEditor.caret))
    }

    var isInsideWord: Bool {
        guard let before = textBeforeTyping else { return false }
        let after =
            typesRefine ? refineText.dropFirst(refineEditor.selection?.upperBound ?? refineEditor.caret) : draft.suffix(cursorTailCount)
        return before == wordCut || AutoLanguage.spaceBefore(after: after.first.map(String.init))
    }

    func noteDeleted(_ deleted: Character?) {
        wordCut = AutoLanguage.spaceBefore(after: deleted.map(String.init)) ? textBeforeTyping : nil
    }

    func leaveToTheSystem(_ event: KeyEvent) -> Response? {
        let modifiers = event.modifiers.subtracting(.capsLock).subtracting(.sides)
        let switches = modifiers.subtracting(.shift) == .command && Self.switcherKeys.contains(event.usage)
        let takesPicture = modifiers.subtracting(.control) == [.command, .shift] && Self.screenshotKeys.contains(event.usage)
        return isComposing && (switches || takesPicture) ? .passThrough : nil
    }

    private static let switcherKeys: Set<UInt16> = [0x2B, 0x35, 0x64]
    private static let screenshotKeys: Set<UInt16> = [0x20, 0x21, 0x22, 0x23]

    func returnForCommandDraft(_ event: KeyEvent) -> KeyEvent {
        let primary = Modifiers.kind(modifierRoles.primary)
        guard event.key == .enter || event.key == .keypadEnter, event.modifiers.subtracting(.capsLock) == primary,
            isCommandDraft || oneAt != nil || followUpWordsToPick
        else { return event }
        var plain = event
        plain.modifiers.remove(primary)
        return plain
    }

    public func passwordFieldTakesOver() -> [Effect] {
        leavesNothing ? dropCommandDraft(because: .secureInput) : commitAsTyped()
    }

    func dropCommandDraft(because reason: VoiceEnd? = nil) -> [Effect] {
        let ended = reason.flatMap { reason in voice.id.map { cancelVoice($0, refresh: false, because: reason) } } ?? []
        return ended + finish(committing: "", leaving: true)
    }

    func convertBeforeCursorMove() -> [Effect] {
        guard let engine, engine.snapshot().isComposing else { return [] }
        let effects = convertComposition(engine)
        setLevelOnePhase()
        return effects
    }
}
