import AllInOneIMECore

extension ComposerSession {
    func capsLockDown(_ key: ReadKey) -> [Output] {
        let others = key.modifiers.subtracting(.capsLock).subtracting(.sides)
        guard key.modifiers.contains(.capsLock), others.isEmpty, !key.isRepeat, !capsLockGoesOff, !field.secure, keptDraft == nil,
            host.typingConfig.switchKey == .capsLock, host.canTurnCapsLockOff(for: self)
        else { return [] }
        capsLockGoesOff = true
        let input = composer.input
        let effects = composer.shiftTapped()
        let outputs = map(effects, from: .key)
        typingFollows(effects, from: .click)
        if composer.input != input { inputSwitched(from: input) }
        return outputs
    }

    func capsLockUp() {
        guard capsLockGoesOff else { return }
        capsLockGoesOff = false
        host.turnCapsLockOff(for: self)
    }
}
