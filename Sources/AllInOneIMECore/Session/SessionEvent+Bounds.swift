import Foundation

extension SessionEvent {
    static let hostLimit = Int(Int32.max)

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
            return .selectText(
                selected.flatMap { Self.sane($0.range) == nil ? nil : $0 }.map {
                    ChatTextSelection(row: Self.held($0.row), range: $0.range, text: $0.text)
                })
        case let .clipboard(content, id): return .clipboard(content, id: Self.id(id))
        case let .field(context, id, focus): return .field(context.bounded, id: Self.id(id), focus: focus)
        case let .selection(selected, id): return .selection(selected.map(\.bounded), id: id)
        default: return self
        }
    }

    static func held(_ value: Int) -> Int { min(max(value, -hostLimit), hostLimit) }

    static func sane(_ range: Range<Int>?) -> Range<Int>? {
        guard let range, range.lowerBound >= 0, range.upperBound <= hostLimit else { return nil }
        return range
    }

    static func id(_ id: Int) -> Int { max(id, -Int.max) }
}

extension FieldContext {
    var bounded: FieldContext {
        var context = self
        context.selectedRange = SessionEvent.sane(selectedRange)
        context.selection = selection?.bounded
        return context
    }
}

extension Composer.Selection {
    var bounded: Composer.Selection { Composer.Selection(text: text, range: SessionEvent.sane(range)) }
}
