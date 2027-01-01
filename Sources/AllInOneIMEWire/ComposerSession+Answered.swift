import AllInOneIMECore
import Foundation

extension ComposerSession {
    func staysPrivate(after old: WireField) {
        if field.keepsNothing {
            context = nil
            if field != old { typingUnsure = nil }
        }
        guard field.keepsNothing || textStaysHere else { return }
        keptResult?.forgetsTicket()
        if let line = suggesting.line, line.agentResultShown { send(autocompleteActions(line.hideAgentResult())) }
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
        guard isFocused, sent.focus == focusSerial, !field.keepsNothing || sent.field == field else { return }
        let read = sent.read ? push : nil
        if let context { self.context = context }
        send(draftRead(context, answering: read))
        fieldAnswered(context, read)
        if read != nil, let context { repairsTyping(context) }
        if let read { autocompleteRead(context, answering: read) }
    }
}
