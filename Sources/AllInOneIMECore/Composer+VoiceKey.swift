import Foundation

extension Composer {
    public enum Voice: Equatable, Sendable {
        case off
        case listening(id: Int, text: String)
        case finishing(id: Int, text: String)

        public var id: Int? {
            switch self {
            case .off: return nil
            case let .listening(id, _), let .finishing(id, _): return id
            }
        }

        public var text: String {
            switch self {
            case .off: return ""
            case let .listening(_, text), let .finishing(_, text): return text
            }
        }

        public var isListening: Bool {
            if case .listening = self { return true }
            return false
        }
    }

    struct VoiceKeys {
        var armed = false
        var sided = false
        var pressedAt: TimeInterval = 0
        var pair: (at: TimeInterval, both: Bool)?
        var handsFree = false
        var heldOff = false

        mutating func keyPressed() { (armed, pair) = (false, nil) }
    }

    var voiceArmed: Bool {
        get { voiceKeys.armed }
        set { voiceKeys.armed = newValue }
    }

    public static let voiceArmDelay: TimeInterval = 0.45

    public static let voiceSilenceLimit: TimeInterval = 30

    func handleVoiceKey(key: Key, modifiers: KeyModifiers, timestamp: TimeInterval) -> [Effect]? {
        if let toggled = voicePairChanged(key: key, modifiers: modifiers, timestamp: timestamp) { return toggled }
        let voiceKey = modifierRoles.voiceHold, (held, either, sides) = voiceKeyBits
        let sided = !modifiers.isDisjoint(with: sides)
        if case let .listening(id, text) = voice, !voiceKeys.handsFree {
            let released = voiceKeys.sided ? !modifiers.contains(held) : !modifiers.contains(either)
            if released {
                return shortcutCause(releasedAt: timestamp).map { cancelVoice(id, because: $0) } ?? releaseVoice(id: id, text: text)
            }
            return key == voiceKey ? [] : nil
        }
        guard key == voiceKey else {
            voiceArmed = false
            return nil
        }
        shiftPressedAt = nil
        let down = sided ? modifiers.contains(held) : modifiers.contains(either)
        if down {
            let others = modifiers.subtracting([either, held, .capsLock])
            guard others.isEmpty, !voice.isListening, voiceEnabled, engine != nil, !voiceKeys.heldOff else {
                voiceArmed = false
                return []
            }
            (voiceKeys.armed, voiceKeys.sided, voiceKeys.pressedAt) = (true, sided, timestamp)
            return [.armVoice(delay: Self.voiceArmDelay)]
        }
        guard voiceArmed else { return [] }
        voiceArmed = false
        let heldFor = max(timestamp - voiceKeys.pressedAt, 0)
        return heldAlone(for: heldFor) && !pointerMovedWithin(heldFor) && tapSaysHowToTalk ? [.notice(messages.holdToTalk)] : []
    }

    private var tapSaysHowToTalk: Bool {
        modifierRoles.voiceHold.modifierKind != nil || fnKeyAction() == .nothing
    }

    private var voiceKeyBits: (held: Modifiers, either: Modifiers, sides: Modifiers) {
        guard case let .modifier(kind, side) = modifierRoles.voiceHold else { return (.function, .function, []) }
        return (Modifiers.side(side, of: kind), Modifiers.kind(kind), Modifiers.sides(of: kind))
    }

    var voiceKeyWithKeys: Modifiers { modifierRoles.voiceHold.modifierKind.map(Modifiers.kind) ?? [] }

    private func heldAlone(for seconds: TimeInterval) -> Bool {
        !keyPressedWithin(seconds) && !pointerUsedWithin(seconds)
    }

    private func shortcutCause(releasedAt timestamp: TimeInterval) -> VoiceEnd? {
        let heldFor = max(timestamp - voiceKeys.pressedAt, 0)
        return keyPressedWithin(heldFor) ? .anotherKey : pointerUsedWithin(heldFor) ? .pointer : nil
    }

    public func voiceHoldElapsed(
        stillHeld: Bool = true, now: TimeInterval? = nil,
        pointerMoved: (TimeInterval) -> Bool = { _ in false }
    ) -> [Effect] {
        let heldFor = now.map { max($0 - voiceKeys.pressedAt, 0) } ?? 0
        return forField(voiceHeld(stillHeld: stillHeld && heldAlone(for: heldFor) && !pointerMoved(heldFor)))
    }

    private func voiceHeld(stillHeld: Bool) -> [Effect] {
        guard voiceArmed, !voice.isListening else { return [] }
        (voiceKeys.armed, voiceKeys.handsFree) = (false, false)
        return stillHeld ? endFinishing() + startVoice() : []
    }

    func releaseVoice(id: Int, text: String) -> [Effect] {
        voice = .finishing(id: id, text: text)
        return [.stopVoice(id: id), .showPanel]
    }
}

extension Composer.Messages {
    static func holdToTalk(_ t: InterfaceWords, _ terms: PlatformTerms) -> String {
        let key = terms.voiceKey
        return terms.voiceKeyHasSide ? t.tr("按住右 \(key) 说话", "Hold right \(key) to talk") : t.tr("按住 \(key) 说话", "Hold \(key) to talk")
    }

    static func voicePair(_ t: InterfaceWords, _ terms: PlatformTerms, _ toggle: Key.ModifierKind) -> String {
        let (key, other) = (terms.voiceKey, terms.name(toggle))
        return terms.voiceKeyHasSide ? t.tr("右 \(key)+\(other)", "right \(key)+\(other)") : "\(key) \(other)"
    }
}
