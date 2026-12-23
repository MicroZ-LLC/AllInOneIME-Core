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

    func returnForCommandDraft(_ event: KeyEvent) -> KeyEvent {
        let primary = Modifiers.kind(modifierRoles.primary)
        guard event.key == .enter || event.key == .keypadEnter, event.modifiers.subtracting(.capsLock) == primary,
              isCommandDraft || oneAt != nil else { return event }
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
