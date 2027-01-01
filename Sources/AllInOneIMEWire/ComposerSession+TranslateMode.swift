import AllInOneIMECore
import Foundation

public struct ShiftHoldProbe: Sendable {
    public var now: @Sendable () -> TimeInterval
    public var pointer: @Sendable () -> CGPoint
    public var isHeld: @Sendable () -> Bool
    public var clicked: @Sendable () -> Bool
    public var stickyKeys: @Sendable () -> Bool

    public init(
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        pointer: @escaping @Sendable () -> CGPoint = { CGPoint() }, isHeld: @escaping @Sendable () -> Bool = { true },
        clicked: @escaping @Sendable () -> Bool = { false }, stickyKeys: @escaping @Sendable () -> Bool = { false }
    ) {
        (self.now, self.pointer, self.isHeld, self.clicked, self.stickyKeys) = (now, pointer, isHeld, clicked, stickyKeys)
    }
}

struct ShiftHolding {
    var hold: TranslateMode.ShiftHold
    var press = 0

    init(_ probe: ShiftHoldProbe) {
        hold = TranslateMode.ShiftHold(now: probe.now, pointer: probe.pointer, stickyKeys: probe.stickyKeys)
    }

    mutating func end() {
        hold.cancel()
        press += 1
    }
}

extension ComposerSession {
    public var showsTranslateChip: Bool {
        isFocused && !leaving && !field.secure && composer.translateModeChip() != nil
    }

    func translateModeFocused() -> [Output] {
        holding.hold.resync(shiftDown: false)
        holding.press += 1
        let outputs = map(composer.setTranslateMode(host.translateSession(in: self)), from: .async)
        return outputs + translateChipBack()
    }

    func translateChipBack() -> [Output] {
        showsTranslateChip && !panelShown ? panelNow() : []
    }

    func shiftMoved(_ change: ModifierChange) {
        guard holding.hold.flagsChanged(key: change.key, modifiers: change.modifiers) else {
            if holding.hold.held == nil { shiftHoldEnds() }
            return
        }
        holding.press += 1
        guard host.holdingShiftTranslates(in: self) else { return holding.end() }
        _ = host.shiftHold.clicked()
        let press = holding.press
        for wait in [TranslateMode.ShiftHold.hintAfter, TranslateMode.ShiftHold.toggleAfter] {
            host.later(wait) { [weak self] in
                self?.whenAlive { [weak self] in self?.shiftStillHeld(press) }
            }
        }
    }

    func shiftHoldEnds() {
        holding.end()
        guard hintsAtShiftHold else { return }
        hintsAtShiftHold = false
        host.shiftHoldEnded(in: self)
    }

    private func shiftStillHeld(_ press: Int) {
        guard press == holding.press, holding.hold.held != nil else { return }
        guard isFocused, !field.secure, host.shiftHold.isHeld(), host.holdingShiftTranslates(in: self) else { return shiftHoldEnds() }
        switch holding.hold.poll(pointerUsed: host.shiftHold.clicked()) {
        case .hint?:
            hintsAtShiftHold = true
            host.shiftHeld(.hint, in: self)
        case .toggle?:
            shiftHoldEnds()
            host.shiftHeld(.toggle, in: self)
        case nil:
            if holding.hold.held == nil { shiftHoldEnds() }
        }
    }
}
