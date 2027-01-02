import Foundation

extension Composer {
    public func leaveField(_ reason: VoiceEnd = .focusLost) -> [Effect] {
        let dropped = leftWhileListening(reason)
        modifierChangesMissed()
        return dropped + commitAll(convertingComposition: false, because: reason)
    }

    func leaveFieldThatKeepsNothing() -> [Effect] {
        let lettersStay = engineState.isComposing && !(oneAt != nil && draft == commandTrigger)
        guard lettersStay, voice == .off, parkedForSelection == nil, !selectionPending, !leavesNothing else { return leaveField() }
        modifierChangesMissed()
        return commitAsTyped()
    }

    public func leftWhileListening(_ reason: VoiceEnd) -> [Effect] {
        guard case let .listening(id, _) = voice else { return [] }
        return cancelVoice(id, because: reason)
    }

    var waitsForField: Bool {
        phase == .drafting && voice == .off && parkedForSelection == nil && !selectionPending && translateMode == nil
            && pendingAccent == nil && hangul.isEmpty && codeWord == nil && draftCommand?.kind != .note
    }

    public func keepsDraftForField() -> Bool {
        if dropsCommandDraft || oneAt != nil { typePendingAccent() }
        guard waitsForField else { return false }
        modifierChangesMissed()
        return true
    }

    func engineChanged() {
        let composed = engineState.isComposing
        engineState = engine?.snapshot() ?? .empty
        if composed, !engineState.isComposing, phase == .drafting { setLevelOnePhase() }
    }
}
