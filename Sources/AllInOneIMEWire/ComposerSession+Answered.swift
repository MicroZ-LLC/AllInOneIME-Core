import AllInOneIMECore
import Foundation

extension ComposerSession {
    func staysPrivate() {
        if field.keepsNothing { context = nil }
        if field.keepsNothing || textStaysHere { keptResult?.forgetsTicket() }
    }

    func identityChanged() {
        dropKeptDraft()
        typingUnsure = nil
        typingFocused()
        conversationFieldChanged()
    }

    func applied(_ push: UInt32, ok: Bool, context: WireContext?, sent: SentPush) {
        typingAnswered(push, ok: ok)
        puttingIn.removeValue(forKey: push)?(ok)
        guard isFocused, sent.focus == focusSerial else { return }
        let read = sent.read ? push : nil
        if let context { self.context = context }
        send(draftRead(context, answering: read))
        fieldAnswered(context, read)
        if read != nil, let context { send(typingRepaired(context)) }
        if let read { autocompleteRead(context, answering: read) }
    }
}
