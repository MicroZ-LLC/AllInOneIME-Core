import Foundation

extension ModifierRoles {
    public var pick: Key.ModifierKind { .option }
}

extension KeyEvent {
    public var placeDigit: Int? {
        switch usage {
        case 0x1E...0x26: return Int(usage - 0x1E) + 1
        case 0x27, 0x62: return 0
        case 0x59...0x61: return Int(usage - 0x59) + 1
        default: return nil
        }
    }
}

extension Composer {
    func handleNumberedPick(_ event: KeyEvent) -> Response? {
        guard placesPick(event), let digit = event.placeDigit else { return nil }
        if isQuestionChat, phase == .choosing, showsHandoff { return .consumed(digit >= 1 ? handOff(digit: digit) : []) }
        let question = questionRowsByPlace
        guard oneAt != nil || question > 0 else { return nil }
        if oneAt != nil { return .consumed(pickOneAt(place: digit)) }
        guard digit >= 1, digit <= question else { return .consumed() }
        return .consumed(choose(index: digit - 1))
    }

    private func pickOneAt(place: Int) -> [Effect] {
        guard place >= 1 else { return [] }
        if oneAtFolded, !oneAtTypesWords {
            if place == 1 { return choose(index: oneAtHighlighted - oneAtFirstVisible) }
            openOneAtList()
            return [.showPanel]
        }
        return place <= (oneAtTypesWords ? engineState.candidates.count : oneAtVisible.count) ? choose(index: place - 1) : []
    }

    var questionRowsByPlace: Int {
        guard draftCommand == .question, !engineState.isComposing else { return 0 }
        let asks = questionAskRows.count
        return asks > 0 || readsSelection ? asks + questionMatches.count : 0
    }

    func placesPick(_ event: KeyEvent) -> Bool {
        event.placeDigit != nil
            && event.modifiers.subtracting([.capsLock]).subtracting(Modifiers.sides) == Modifiers.kind(modifierRoles.pick)
    }
}
