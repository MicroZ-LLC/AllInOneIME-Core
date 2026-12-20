import Foundation

extension InputSession {
    func modifiersMissed(shiftDown: Bool) {
        composer.modifierChangesMissed()
        suggestionsModifiersMissed(shiftDown: shiftDown)
    }

    func modifiersInSecureInput(_ change: ModifierChange) {
        if composer.voice != .off { perform(composer.passwordFieldTakesOver()) }
        modifiersMissed(shiftDown: change.modifiers.contains(.shift))
    }

    func capsLockPressed(_ change: ModifierChange) -> Bool {
        guard change.key == .capsLock, change.modifiers.contains(.capsLock) else { return false }
        return change.modifiers.subtracting([.capsLock, .function]).subtracting(.sides).isEmpty && !nothingLeavesDevice()
    }
}
