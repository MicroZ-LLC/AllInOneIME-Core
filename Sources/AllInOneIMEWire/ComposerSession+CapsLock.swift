import AllInOneIMECore

extension ComposerSession {
    func capsLockDown(_ key: ReadKey, t: UInt64) -> [Output] {
        guard !key.isRepeat, !capsLockGoesOff, !field.secure, !input.keepsDraft,
            input.services.loadSettings().switchKey == .capsLock, host.canTurnCapsLockOff(for: self)
        else { return [] }
        let change = ModifierChange(key: .capsLock, modifiers: key.modifiers, timestamp: Double(t) / 1000)
        return outputs(from: .key) { input.handle(.modifiers(change, told(context))).outputs }
    }

    func capsLockUp() {
        guard capsLockGoesOff else { return }
        capsLockGoesOff = false
        host.turnCapsLockOff(for: self)
    }
}
