import AllInOneIMECore
import Foundation

extension ComposerSession {
    func identityChanged() {
        dropKeptDraft()
        typingFocused()
        conversationFieldChanged()
    }

    func applied(_ push: UInt32, ok: Bool, context: WireContext?, sent: SentPush) {
        typingAnswered(push, ok: ok)
        guard isFocused, sent.focus == focusSerial else { return }
        let read = sent.read ? push : nil
        if let context { self.context = context }
        send(draftRead(context, answering: read))
        fieldAnswered(context, read)
        if let read { autocompleteRead(context, answering: read) }
    }
}
