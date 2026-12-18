import Foundation

// The numbers a shell tells the session (a field's ranges, a row, a scroll's steps, a place in a line, the id a read
// answers), made sane once, where they enter the core (`InputSession.handle`): a shell's bug, or a field that reports
// nonsense, then can't make the arithmetic inside trap (an overflow takes the user's keyboard down). A place or a range
// in a field is in UTF-16 units from 0 to `SessionEvent.hostLimit` (no field holds 2 GB of text): one outside that is
// not told (nil), as a shell that couldn't read it says. A row, a step or a place in the panel is held within
// ±`hostLimit`, which no list is near, so a step that large still goes to the end. Every valid event passes unchanged.

extension SessionEvent {
    /// The largest number taken from the shell as a place, a count, a row or a step (Int32's largest).
    static let hostLimit = Int(Int32.max)

    /// `self` with the shell's numbers made sane (above).
    var bounded: SessionEvent {
        switch self {
        case let .key(key, context): return .key(key, context.bounded)
        case let .modifiers(change, context): return .modifiers(change, context.bounded)
        case let .pick(row): return .pick(Self.held(row))
        case let .scroll(steps): return .scroll(Self.held(steps))
        case let .delete(row): return .delete(Self.held(row))
        case let .handoff(digit): return .handoff(Self.held(digit))
        case let .placeCaret(index): return .placeCaret(Self.held(index))
        case let .selectText(selected):
            return .selectText(selected.flatMap { Self.sane($0.range) == nil ? nil : $0 }.map {
                ChatTextSelection(row: Self.held($0.row), range: $0.range, text: $0.text)
            })
        case let .clipboard(content, id): return .clipboard(content, id: Self.id(id))
        case let .field(context, id, focus): return .field(context.bounded, id: Self.id(id), focus: focus)
        case let .selection(selected, id): return .selection(selected.map(\.bounded), id: id)
        default: return self
        }
    }

    /// `value` within ±`hostLimit`.
    static func held(_ value: Int) -> Int { min(max(value, -hostLimit), hostLimit) }

    /// `range` where it is a place in a field (0 ... `hostLimit`), else nil.
    static func sane(_ range: Range<Int>?) -> Range<Int>? {
        guard let range, range.lowerBound >= 0, range.upperBound <= hostLimit else { return nil }
        return range
    }

    /// An id the session gave a read (its own counter, or one below 0 for another kind of read), echoed by the shell:
    /// Int.min, which has no negation, as the id next to it (no read's either: dropped as any stale one is).
    static func id(_ id: Int) -> Int { max(id, -Int.max) }
}

extension FieldContext {
    /// The field's selected range and selection's range kept only where they are places in a field (`SessionEvent.sane`).
    var bounded: FieldContext {
        var context = self
        context.selectedRange = SessionEvent.sane(selectedRange)
        context.selection = selection?.bounded
        return context
    }
}

extension Composer.Selection {
    /// Its range kept only where it is a place in a field (`SessionEvent.sane`); its text, as it is.
    var bounded: Composer.Selection { Composer.Selection(text: text, range: SessionEvent.sane(range)) }
}
