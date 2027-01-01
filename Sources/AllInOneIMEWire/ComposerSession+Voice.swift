import AllInOneIMECore
import Foundation

public struct HeldKeyProbe: Sendable {
    public var voiceKeyIsHeld: @Sendable () -> Bool
    public var typed: @Sendable () -> Bool
    public var clicked: @Sendable () -> Bool
    public var pointer: @Sendable () -> CGPoint

    public init(
        voiceKeyIsHeld: @escaping @Sendable () -> Bool = { true }, typed: @escaping @Sendable () -> Bool = { false },
        clicked: @escaping @Sendable () -> Bool = { false }, pointer: @escaping @Sendable () -> CGPoint = { CGPoint() }
    ) {
        (self.voiceKeyIsHeld, self.typed, self.clicked, self.pointer) = (voiceKeyIsHeld, typed, clicked, pointer)
    }
}

struct KeyHolding {
    static let stays: CGFloat = 4

    private var pressed = false
    private var typed = false
    private var clicked = false
    private var pointer = CGPoint.zero

    mutating func begins(_ probe: HeldKeyProbe) {
        (pressed, typed, clicked, pointer) = (true, false, false, probe.pointer())
        _ = (probe.typed(), probe.clicked())
    }

    mutating func ends() { pressed = false }

    mutating func wasTyped(_ probe: HeldKeyProbe) -> Bool {
        guard pressed else { return false }
        if probe.typed() { typed = true }
        return typed
    }

    mutating func clicks() { clicked = pressed || clicked }

    var wasClicked: Bool { pressed && clicked }

    func moved(_ probe: HeldKeyProbe) -> Bool {
        guard pressed else { return false }
        let now = probe.pointer()
        return max(abs(now.x - pointer.x), abs(now.y - pointer.y)) > Self.stays
    }
}

extension ComposerSession {
    func watchHeldKeys() {
        input.services.keyPressedWithin = { [weak self] _ in self.map { $0.holding.wasTyped($0.host.heldKeys) } ?? false }
        input.services.pointerUsedWithin = { [weak self] _ in self?.clickedWhileHeld() ?? false }
        input.services.pointerMovedWithin = { [weak self] _ in self.map { $0.holding.moved($0.host.heldKeys) } ?? false }
        input.services.isVoiceKeyHeld = { [weak self] in
            guard let self, host.heldKeys.voiceKeyIsHeld() else { return false }
            return !peer.trusted || host.ownsForeground(peer)
        }
    }

    func clickedUnseen() {
        guard !composer.isComposing, !composer.wantsPanel, !clipboardActive, !input.keepsDraft, clicked() else { return }
        _ = acting(from: .key) { input.handle(.pointerDown).outputs }
    }

    func clicked() -> Bool {
        let clicked = host.heldKeys.clicked()
        if clicked {
            holding.clicks()
            typingOut?.clicked = true
        }
        return clicked
    }

    private func clickedWhileHeld() -> Bool {
        _ = clicked()
        return holding.wasClicked
    }

    func heldKeyMoves(_ change: ModifierChange) {
        guard watches(change.key) else { return holding.ends() }
        if change.key.modifierKind.map(Modifiers.kind).map(change.modifiers.contains) == true { holding.begins(host.heldKeys) }
    }

    func heldKeyMoved(_ change: ModifierChange) {
        if change.key.modifierKind.map(Modifiers.kind).map(change.modifiers.contains) != true { holding.ends() }
    }

    private func watches(_ key: Key) -> Bool {
        let roles = composer.modifierRoles
        return key == roles.voiceHold || key.modifierKind == roles.voiceToggle || key.modifierKind == .shift
    }

    public func userAway() {
        whenAlive { [self] in
            guard composer.voice.isListening else { return }
            log("session \(sid): the user is away: the recording stops, nothing of it goes in")
            run(from: .async) { $0.leftWhileListening(.away) }
        }
    }
}
