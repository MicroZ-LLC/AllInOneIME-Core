import Foundation

extension InputSession {
    func modifiers(_ change: ModifierChange, _ context: FieldContext) -> Bool {
        prepareKeyField(context)
        guard !(context.secure || field.secure) else {
            modifiersInSecureInput(change)
            return false
        }
        ensureLevelOne()
        let settings = services.loadSettings(), switchKey = settings.switchKey, shown = clipboard.shown
        (composer.shiftTapSwitches, composer.shapeCode, composer.voiceKeys.heldOff) = (
            switchKey == .shift, shown ? nil : settings.typedShapeCode, shown
        )
        suggestionsModifiers(change)
        let late = change.late, pointerUsed = services.pointerUsedWithin
        let keyPressed = services.keyPressedWithin, moved = services.pointerMovedWithin
        composer.pointerUsedWithin = { pointerUsed($0 + late) }
        composer.keyPressedWithin = { keyPressed($0 + late) }
        composer.pointerMovedWithin = { moved($0 + late) }
        composer.fnKeyAction = services.fnKeyAction
        keyContext = context
        if let taken = clipboardOptionTap(change) {
            keyContext = nil
            return taken
        }
        let before = composer.input
        perform(composer.handleFlagsChanged(key: change.key, modifiers: change.modifiers, timestamp: change.timestamp))
        if switchKey == .capsLock, capsLockPressed(change) {
            perform(composer.shiftTapped())
            emit(.platform(.setCapsLock(false)))
        }
        keyContext = nil
        learningSwitched(from: before)
        return composer.tookModifierChange
    }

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
