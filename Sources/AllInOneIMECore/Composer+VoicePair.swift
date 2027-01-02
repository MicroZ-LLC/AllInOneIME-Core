import Foundation

extension Composer {
    func voicePairChanged(key: Key, modifiers held: Modifiers, timestamp: TimeInterval) -> [Effect]? {
        if isAltGraphsOwnControl(key) { return nil }
        let modifiers = voiceKeys.pair != nil || holdsVoiceSide(held) ? held.subtracting(.altGraph) : held
        guard let kind = modifierRoles.voiceToggle, key == modifierRoles.voiceHold || key.modifierKind == kind else {
            voiceKeys.pair = nil
            return nil
        }
        let toggle: Modifiers = Modifiers.kind(kind).union(Modifiers.sides(of: kind))
        let voiceBits = voicePairBits
        let voiceDown = !modifiers.isDisjoint(with: voiceBits), toggleDown = modifiers.contains(Modifiers.kind(kind))
        guard modifiers.subtracting(toggle).subtracting(voiceBits).subtracting(.capsLock).isEmpty,
            !modifiers.isSuperset(of: Modifiers.sides(of: kind))
        else {
            voiceKeys.pair = nil
            return nil
        }
        switch (voiceDown, toggleDown, voiceKeys.pair) {
        case (true, true, let pair?):
            if case .listening = voice, !voiceKeys.handsFree { voiceKeys.pair = nil } else { voiceKeys.pair = (pair.at, true) }
            return nil
        case (true, true, nil):
            return nil
        case (_, _, let pair?) where pair.both:
            voiceKeys.pair = nil
            let heldFor = max(timestamp - pair.at, 0)
            guard !keyPressedWithin(heldFor), !pointerUsedWithin(heldFor), !pointerMovedWithin(heldFor) else { return nil }
            return voicePairTapped()
        case (false, false, _):
            voiceKeys.pair = nil
            return nil
        default:
            voiceKeys.pair = pairKeyDown(key, modifiers, kind: kind, voiceDown: voiceDown) ? voiceKeys.pair ?? (timestamp, false) : nil
            return nil
        }
    }

    private func holdsVoiceSide(_ modifiers: Modifiers) -> Bool {
        guard case let .modifier(kind, side) = modifierRoles.voiceHold else { return false }
        return modifiers.contains(Modifiers.side(side, of: kind))
    }

    private func isAltGraphsOwnControl(_ key: Key) -> Bool {
        voiceKeys.pair != nil && key == .modifier(.control, .left) && modifierRoles.voiceHold == .modifier(.control, .right)
    }

    private func pairKeyDown(_ key: Key, _ modifiers: Modifiers, kind: Key.ModifierKind, voiceDown: Bool) -> Bool {
        guard key != modifierRoles.voiceHold, case let .modifier(_, side) = key else { return voiceDown }
        let sided = !modifiers.isDisjoint(with: Modifiers.sides(of: kind))
        return sided ? modifiers.contains(Modifiers.side(side, of: kind)) : modifiers.contains(Modifiers.kind(kind))
    }

    private var voicePairBits: Modifiers {
        guard let kind = modifierRoles.voiceHold.modifierKind else { return .function }
        return Modifiers.kind(kind).union(Modifiers.sides(of: kind))
    }

    private func voicePairTapped() -> [Effect] {
        switch voice {
        case .off, .finishing:
            guard voiceEnabled, engine != nil, !voiceKeys.heldOff else { return [] }
            voiceArmed = false
            let effects = endFinishing() + startVoice()
            voiceKeys.handsFree = true
            return effects
        case let .listening(id, text) where voiceKeys.handsFree:
            return releaseVoice(id: id, text: text)
        case .listening:
            return []
        }
    }

    func endFinishing() -> [Effect] {
        guard case let .finishing(id, text) = voice else { return [] }
        return heardSoFar(id: id, text: text, because: .nextRecording)
    }

    public func voiceEnded(before event: KeyEvent) -> [Effect] {
        guard event.key != .escape, !isActionKey(event) else { return [] }
        switch voice {
        case let .listening(id, text) where voiceKeys.handsFree, let .finishing(id, text):
            return heardSoFar(id: id, text: text, because: .anotherKey)
        case .listening, .off:
            return []
        }
    }

    func heardSoFar(id: Int, text: String, because reason: VoiceEnd) -> [Effect] {
        voiceEnds(reason, heard: .putIn)
        actsAfterVoice = false
        return [.cancelVoice(id: id)] + voiceFinished(text, id: id)
    }

    public func voiceSilent(id: Int) -> [Effect] { leftOn(id, because: .silence) }

    public func voiceLimitReached(id: Int) -> [Effect] { leftOn(id, because: .limit) }

    private func leftOn(_ id: Int, because reason: VoiceEnd) -> [Effect] {
        guard case let .listening(listening, text) = voice, listening == id, voiceKeys.handsFree else { return [] }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return forField(cancelVoice(id, because: reason)) }
        voiceEnds(reason, heard: .toCome)
        return forField(releaseVoice(id: id, text: text))
    }

    public var listensHandsFree: Bool {
        guard case .listening = voice else { return false }
        return voiceKeys.handsFree
    }
}
