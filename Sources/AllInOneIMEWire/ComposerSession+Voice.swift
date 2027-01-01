import AllInOneIMECore
import Foundation

public struct VoiceKeyProbe: Sendable {
    public var isHeld: @Sendable () -> Bool
    public var typed: @Sendable () -> Bool
    public var clicked: @Sendable () -> Bool
    public var pointer: @Sendable () -> CGPoint

    public init(
        isHeld: @escaping @Sendable () -> Bool = { true }, typed: @escaping @Sendable () -> Bool = { false },
        clicked: @escaping @Sendable () -> Bool = { false }, pointer: @escaping @Sendable () -> CGPoint = { CGPoint() }
    ) {
        (self.isHeld, self.typed, self.clicked, self.pointer) = (isHeld, typed, clicked, pointer)
    }
}

struct VoiceHolding {
    static let stays: CGFloat = 4

    var arm = 0
    var heardAt: TimeInterval = 0
    private var pressed = false
    private var typed = false
    private var clicked = false
    private var pointer = CGPoint.zero

    mutating func begins(_ probe: VoiceKeyProbe) {
        guard !pressed else { return }
        (pressed, typed, clicked, pointer) = (true, false, false, probe.pointer())
        _ = (probe.typed(), probe.clicked())
    }

    mutating func ends() { pressed = false }

    mutating func wasTyped(_ probe: VoiceKeyProbe) -> Bool {
        guard pressed else { return false }
        if probe.typed() { typed = true }
        return typed
    }

    mutating func wasClicked(_ probe: VoiceKeyProbe) -> Bool {
        guard pressed else { return false }
        if probe.clicked() { clicked = true }
        return clicked
    }

    func moved(_ probe: VoiceKeyProbe) -> Bool {
        guard pressed else { return false }
        let now = probe.pointer()
        return max(abs(now.x - pointer.x), abs(now.y - pointer.y)) > Self.stays
    }
}

extension ComposerSession {
    private var talks: Bool { composer.voiceEnabled || composer.voice != .off }

    func watchVoiceKey() {
        composer.keyPressedWithin = { [weak self] _ in self.map { $0.voicing.wasTyped($0.host.voiceKey) } ?? false }
        composer.pointerUsedWithin = { [weak self] _ in self.map { $0.voicing.wasClicked($0.host.voiceKey) } ?? false }
        composer.pointerMovedWithin = { [weak self] _ in self.map { $0.voicing.moved($0.host.voiceKey) } ?? false }
    }

    func voiceKeyMoved(_ change: ModifierChange) {
        let roles = composer.modifierRoles
        guard talks, change.key == roles.voiceHold || change.key.modifierKind == roles.voiceToggle else { return voicing.ends() }
        if holdsVoiceKey(change) { voicing.begins(host.voiceKey) }
    }

    func voiceKeyFollowed(_ change: ModifierChange) {
        if !holdsVoiceKey(change) { voicing.ends() }
    }

    private func holdsVoiceKey(_ change: ModifierChange) -> Bool {
        let roles = composer.modifierRoles
        return [roles.voiceHold.modifierKind, roles.voiceToggle].compactMap { $0 }.map(Modifiers.kind)
            .contains(where: change.modifiers.contains)
    }

    func voiceKeyForgotten() {
        voicing.arm += 1
        voicing.ends()
    }

    func armingUnheard(_ effects: [Composer.Effect]) -> [Composer.Effect] {
        effects.filter { effect in
            guard case let .armVoice(delay) = effect, refusal(of: effect, from: .key) != nil else { return true }
            if !peer.trusted { armVoice(after: delay) }
            return false
        }
    }

    public func armVoice(after delay: TimeInterval) {
        voicing.arm += 1
        let arm = voicing.arm
        host.later(delay) { [weak self] in
            self?.whenAlive { [weak self] in
                guard let self, arm == voicing.arm, isFocused, !field.secure, keptDraft == nil else { return }
                let held = host.voiceKey.isHeld() && (!peer.trusted || host.ownsForeground(peer))
                run(from: .async) { $0.voiceHoldElapsed(stillHeld: held, pointerMoved: { [self] _ in voicing.moved(host.voiceKey) }) }
            }
        }
    }

    func voiceStarts(_ id: Int) {
        guard composer.listensHandsFree, composer.voice.id == id else { return }
        voicing.heardAt = host.shiftHold.now()
        voiceWaits(Composer.voiceSilenceLimit) { $0.voiceSilenceElapsed(id) }
        voiceWaits(host.typingConfig.voiceLimit) { session in
            guard session.composer.listensHandsFree, session.composer.voice.id == id else { return }
            session.run(from: .async) { $0.voiceLimitReached(id: id) }
        }
    }

    private func voiceWaits(_ seconds: TimeInterval, _ then: @escaping @Sendable (ComposerSession) -> Void) {
        host.later(seconds) { [weak self] in
            self?.whenAlive { [weak self] in
                if let self { then(self) }
            }
        }
    }

    private func voiceSilenceElapsed(_ id: Int) {
        guard composer.listensHandsFree, composer.voice.id == id else { return }
        let rest = voicing.heardAt + Composer.voiceSilenceLimit - host.shiftHold.now()
        guard rest > 0.01 else { return run(from: .async) { $0.voiceSilent(id: id) } }
        voiceWaits(rest) { $0.voiceSilenceElapsed(id) }
    }

    public func voiceHeard(_ update: VoiceUpdate) {
        whenAlive { [self] in
            if case let .text(text, id) = update, composer.voice.id == id, text != composer.voice.text {
                voicing.heardAt = host.shiftHold.now()
            }
            run(from: .async) { composer in
                switch update {
                case let .text(text, id): return composer.voiceText(text, id: id)
                case let .finished(text, id): return composer.voiceFinished(text, id: id)
                case let .failed(message, id): return composer.voiceFailed(message, id: id)
                }
            }
        }
    }

    public func userAway() {
        whenAlive { [self] in
            guard composer.voice.isListening else { return }
            log("session \(sid): the user is away: the recording stops, nothing of it goes in")
            run(from: .async) { $0.leftWhileListening(.away) }
        }
    }
}
