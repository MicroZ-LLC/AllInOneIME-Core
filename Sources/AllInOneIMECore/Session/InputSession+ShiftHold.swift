import Foundation

extension InputSession {
    public func shiftHoldEnds() -> [SessionOutput] { collect { endShiftHold() } }

    func endShiftHold() {
        shiftHold.keyDown()
        suggesting.shift += 1
        holdHintEnds()
    }

    func holdHintEnds() {
        guard let hint = suggesting.hint else { return }
        suggesting.hint = nil
        _ = endNotice(hint)
    }

    var shiftHoldTranslates: Bool {
        services.loadSettings().translateAsYouType || services.suggestions.translateAsYouType()
    }
}
