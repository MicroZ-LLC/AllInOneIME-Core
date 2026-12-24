import Foundation

public struct SentText: Equatable, Sendable {
    static let latestTyped = 8
    var app: String?
    var last: Set<Character>
    var at: Int

    func isStillTold(_ told: Character?, at caret: Range<Int>?, in app: String?) -> Bool {
        guard let told, let caret, caret.isEmpty, app == self.app else { return false }
        return last.contains(told) && caret.lowerBound >= at && caret.lowerBound <= at + Self.latestTyped
    }
}

extension InputSession {
    func sentTextWants(for key: KeyEvent, context: FieldContext) -> FieldContext.Parts {
        let field = context.field ?? field
        guard key.isReturn, !composer.isComposing, !field.secure, !field.textStaysHere, services.emptiedUnseen(field.app) else { return [] }
        return [.selectedRange, .beforeCaret]
    }

    func followSentText(_ key: KeyEvent, typedBefore: Character?) {
        guard key.isReturn else {
            if !key.movesOrDeletes { lastTyped.caretOffsetRead.sentText = nil }
            return
        }
        lastTyped.caretOffsetRead.sentText = sentText(typedBefore: typedBefore)
    }

    private func sentText(typedBefore: Character?) -> SentText? {
        guard let context = keyContext, context.read.contains(.beforeCaret), case let .text(before) = context.beforeCaret,
              let caret = context.selectedRange, caret.isEmpty else { return nil }
        let app = (context.field ?? field).app
        let last = Set([typedBefore, before.last].compactMap { $0 }.filter { !Composer.opensList(after: $0) })
        guard services.emptiedUnseen(app), !last.isEmpty else { return nil }
        return SentText(app: app, last: last, at: caret.lowerBound)
    }

    func tellsSentText(_ told: Character?, in context: FieldContext) -> Bool {
        let app = (context.field ?? field).app, read = lastTyped.caretOffsetRead
        guard let sent = read.sentText, services.emptiedUnseen(app), !read.toldFilled(focus: fieldSession) else { return false }
        return sent.isStillTold(told, at: context.selectedRange, in: app)
    }
}

private extension KeyEvent {
    var isReturn: Bool { key == .enter || key == .keypadEnter }

    var movesOrDeletes: Bool {
        switch key {
        case .backspace, .arrow, .escape: true
        default: false
        }
    }
}
