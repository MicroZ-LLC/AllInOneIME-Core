import Foundation

extension Composer {
    struct OptionTap {
        var pressed: (key: Key, at: TimeInterval)?
        var down: [Key] = []
        var kept: Key?
        var tookChange = false
    }

    var optionPressed: (key: Key, at: TimeInterval)? {
        get { optionTap.pressed }
        set { optionTap.pressed = newValue }
    }

    public var tookModifierChange: Bool { optionTap.tookChange }

    public func modifierChangesMissed() {
        optionTap = OptionTap()
        (voiceKeys.armed, voiceKeys.pair) = (false, nil)
    }

    public func secureInputTookKey(_ event: KeyEvent) -> [Effect] {
        shiftPressedAt = nil
        voiceKeys.keyPressed()
        optionTapEnded(by: event)
        return selectionRead(nil)
    }

    func optionTapEnded(by event: KeyEvent) {
        optionPressed = nil
        if !event.modifiers.contains(Modifiers.kind(modifierRoles.actionTap)) { (optionTap.down, optionTap.kept) = ([], nil) }
    }

    func optionTapUnderPanel(key: Key, modifiers: Modifiers, timestamp: TimeInterval) -> Bool {
        shiftPressedAt = nil
        let held = optionTapHeld(key: key, modifiers: modifiers, timestamp: timestamp, underPanel: true)
        return tookModifierChange && held.map { !pointerUsedWithin($0) } == true
    }

    func optionTapHeld(key: Key, modifiers: KeyModifiers, timestamp: TimeInterval, underPanel: Bool = false) -> TimeInterval? {
        optionTap.tookChange = false
        guard case let .modifier(kind, keySide) = key, kind == modifierRoles.actionTap else {
            (optionTap.pressed, optionTap.kept) = (nil, nil)
            if !modifiers.contains(Modifiers.kind(modifierRoles.actionTap)) { optionTap.down = [] }
            return nil
        }
        let side = Modifiers.side(keySide, of: kind), either = Modifiers.kind(kind)
        let sided = !modifiers.isDisjoint(with: Modifiers.sides(of: kind))
        let down = sided ? modifiers.contains(side) : modifiers.contains(either)
        if down {
            let alone = modifiers.subtracting([either, side, .capsLock]).isEmpty
            if optionTap.down.contains(key) {
                if !alone { optionPressed = nil }
                optionTap.tookChange = optionTap.kept == key
                return nil
            }
            optionTap.down.append(key)
            optionPressed = alone && optionPressed == nil ? (key, timestamp) : nil
            optionTap.kept = optionPressed != nil && (underPanel || mayTypeShapeCode(key)) ? key : nil
            optionTap.tookChange = optionTap.kept != nil
            return nil
        }
        defer { optionPressed = nil }
        optionTap.down.removeAll { $0 == key }
        if optionTap.kept == key { (optionTap.kept, optionTap.tookChange) = (nil, true) }
        guard let pressed = optionPressed, pressed.key == key else { return nil }
        let held = timestamp - pressed.at
        return held <= Self.optionTapWindow ? max(held, 0) : nil
    }

    private func mayTypeShapeCode(_ key: Key) -> Bool {
        actionKey != .optionTap && key == modifierRoles.shapeCodeTap.key && shapeCode != nil && pinyinScheme.isPinyin
            && inputLanguage == .chinese && engineState.isComposing && voice == .off
    }

    func shapeCodeTap(_ key: Key) -> [Effect]? {
        guard mayTypeShapeCode(key) else { return nil }
        return handleKeyDown(Self.shapeCodeKey).effects
    }

    static let shapeCodeKey = KeyEvent(key: .character, usage: 0x35, characters: ShapeCode.trigger)
}
