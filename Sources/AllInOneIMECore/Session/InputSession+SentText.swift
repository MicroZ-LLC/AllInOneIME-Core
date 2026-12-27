import Foundation

public struct SentText: Equatable, Sendable {
    static let latestTyped = 8
    var app: String?
    var last: Set<Character>
    var typed: Character?
    var toldAll: Bool
    var at: Int

    func isStillTold(_ told: Character?, at caret: Range<Int>?, in app: String?) -> Bool {
        guard let told, let caret, caret.isEmpty, app == self.app else { return false }
        return last.contains(told) && (at...at + (toldAll ? 0 : Self.latestTyped)).contains(caret.lowerBound)
    }
}

extension InputSession {
    func sentTextWants(for key: KeyEvent, context: FieldContext) -> FieldContext.Parts {
        let field = context.field ?? field
        let sent = lastTyped.caretOffsetRead.sentText.map { $0.app == field.app } ?? false
        guard key.isReturn || sent, !field.secure, !field.textStaysHere, services.emptiedUnseen(field.app),
            passwordField(for: context) != .yes, !secureInputActive()
        else { return [] }
        return !composer.isComposing && (key.isReturn || key.movesOrDeletes) ? [.selectedRange, .beforeCaret] : sent ? .selectedRange : []
    }

    func followSentText(_ key: KeyEvent, typedBefore: Character?) {
        guard key.isReturn else {
            lastTyped.caretOffsetRead.sentText = key.movesOrDeletes || key.isUpOrDown && sentTextIsElsewhere ? sentTextStillTold() : nil
            return
        }
        lastTyped.caretOffsetRead.sentText = sentText(typedBefore: typedBefore)
    }

    private var sentTextIsElsewhere: Bool { (keyContext?.field ?? field).app != lastTyped.caretOffsetRead.sentText?.app }

    private func sentTextStillTold() -> SentText? {
        guard let sent = lastTyped.caretOffsetRead.sentText, let context = keyContext else { return nil }
        guard (context.field ?? field).app == sent.app else { return sent }
        guard case let .text(before) = context.beforeCaret, let last = before.last, let caret = context.selectedRange,
            tellsSentText(last, in: context)
        else { return nil }
        guard last == sent.typed ?? last else { return sent }
        return SentText(app: sent.app, last: [last], typed: last, toldAll: true, at: caret.lowerBound)
    }

    private func sentText(typedBefore: Character?) -> SentText? {
        guard let context = keyContext, context.read.contains(.beforeCaret), let caret = context.selectedRange, caret.isEmpty else {
            return nil
        }
        let app = (context.field ?? field).app
        let told: Character? = if case let .text(before) = context.beforeCaret { before.last } else { nil }
        let last = Set([typedBefore, told].compactMap { $0 }.filter { !Composer.opensList(after: $0) })
        guard services.emptiedUnseen(app), !last.isEmpty else { return nil }
        return SentText(app: app, last: last, typed: typedBefore, toldAll: told == typedBefore ?? told, at: caret.lowerBound)
    }

    func tellsSentText(_ told: Character?, in context: FieldContext) -> Bool {
        let app = (context.field ?? field).app, read = lastTyped.caretOffsetRead
        guard let sent = read.sentText, services.emptiedUnseen(app) else { return false }
        return sent.isStillTold(told, at: context.selectedRange, in: app)
    }
}

private extension KeyEvent {
    var isReturn: Bool { key == .enter || key == .keypadEnter }

    var isUpOrDown: Bool { key == .arrow(.up) || key == .arrow(.down) }

    var movesOrDeletes: Bool {
        switch key {
        case .backspace, .arrow(.left), .arrow(.right), .escape: true
        default: false
        }
    }
}
