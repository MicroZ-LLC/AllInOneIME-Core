import Foundation

struct SelectionReading {
    enum Step: Equatable {
        case none
        case reading
        case read(Composer.Selection, fits: Bool)
        case unread
    }

    private(set) var step = Step.none
    private(set) var rangeTold: Bool? = false
    private(set) var mayBeBlank = false

    var isReading: Bool { step == .reading }

    var selection: Composer.Selection? {
        if case let .read(selection, _) = step { selection } else { nil }
    }

    var fits: Bool {
        if case .read(_, true) = step { true } else { false }
    }

    var isUnread: Bool { selection == nil && !mayBeBlank && (rangeTold != false || step == .unread) }

    var mayCome: Bool { isReading && rangeTold != false && !mayBeBlank }

    var isInTheWay: Bool { mayCome || !mayBeBlank && step == .unread && rangeTold == true }

    mutating func open(
        with told: Composer.Selection?, follows: () -> Bool, rangeTold tellsRange: () -> Bool?, isFirstCharacter: () -> Bool
    ) {
        let usable = told.flatMap { Composer.Selection.isNone($0.text) ? nil : $0 }
        let onlyBlanks = told != nil && usable == nil, reads = usable == nil && follows()
        rangeTold = onlyBlanks && !reads ? false : tellsRange()
        mayBeBlank = onlyBlanks || isFirstCharacter()
        if let usable {
            take(usable)
        } else if reads {
            step = .reading
        } else {
            step = told == nil && rangeTold == true ? .unread : .none
        }
    }

    mutating func take(_ selection: Composer.Selection) {
        step = .read(selection, fits: selection.text.count <= Composer.maxSelectionLength)
    }

    mutating func end(found: Bool) {
        step = !found && rangeTold == true ? .unread : .none
    }

    mutating func giveUp() {
        guard isReading else { return }
        supposeRange()
        step = .unread
    }

    mutating func supposeRange() {
        if isReading, rangeTold == nil { rangeTold = true }
    }

    mutating func nothingIsSelected() { rangeTold = false }

    mutating func selectionIsGone() { (step, rangeTold) = (.none, false) }

    mutating func reset() { step = .none }
}

extension Composer {
    public var selection: Selection? { selectionReading.selection }

    public var selectionPending: Bool { selectionReading.isReading }

    var selectionFits: Bool { selectionReading.fits }

    var selectionUnread: Bool { selectionReading.isUnread }

    var selectionMayCome: Bool { selectionReading.mayCome }

    var selectionInTheWay: Bool { draftStartsWithTrigger && selectionReading.isInTheWay }

    var selectionStays: Bool { selection != nil || selectionInTheWay && (!selectionPending || selectionReading.rangeTold == true) }
}
