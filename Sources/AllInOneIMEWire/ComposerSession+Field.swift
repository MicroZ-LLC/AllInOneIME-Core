import AllInOneIMECore
import Foundation

extension ComposerSession {
    public var fieldInfo: FieldInfo {
        var info = FieldInfo(app: appInUse, terminal: host.runsWhatIsTyped(self), secure: field.secure)
        info.keepsNothing = field.keepsNothing
        info.holdsPasswords = PasswordManagers.contains("win:" + field.process)
        info.offersText = peer.trusted && !field.readOnly
        return info
    }

    public var textStaysHere: Bool { fieldInfo.textStaysHere }

    public var staysUnread: Bool { fieldInfo.staysUnread }

    private var appInUse: String {
        let program = "win:" + field.process.lowercased()
        return field.app.isEmpty || EnglishWords.isRemote(program) ? program : field.app
    }

    func told(_ context: WireContext?) -> FieldContext {
        var told = FieldContext(read: [.secure, .passwordField], secure: field.secure)
        guard let context else { return told }
        told.read.formUnion([.selection, .beforeCaret])
        if let selection = context.selection {
            told.read.insert(.selectedRange)
            told.selectedRange = selection
        }
        told.selection = selected(in: context)
        if !context.before.isEmpty {
            told.beforeCaret = .text(context.before)
        } else {
            told.beforeCaret = context.selection?.lowerBound == 0 ? .nothing : .unknown
        }
        if let after = context.after {
            told.read.insert(.text)
            told.text = FieldText(before: context.before, after: after)
        }
        return told
    }

    func selected(in context: WireContext?) -> Composer.Selection? {
        guard let context, !context.selText.isEmpty else { return nil }
        return Composer.Selection(text: context.selText, range: context.selection)
    }

    var ticket: FieldTicket? {
        guard !textStaysHere, FieldPlace.tellsConversationsApart(nil, app: appInUse) else { return nil }
        var hasher = Hasher()
        hasher.combine(peer.pid)
        hasher.combine(thread)
        hasher.combine(sid)
        return FieldTicket(element: hasher.finalize())
    }

    func askField(then: @escaping (WireContext?) -> Void) {
        guard let id = askField() else { return then(nil) }
        fieldReads[id] = then
    }

    func applied(_ push: UInt32, ok: Bool, context: WireContext?, sent: SentPush) {
        let context = ok ? context : nil
        typingAnswered(push, ok: ok)
        puttingIn.removeValue(forKey: push)?(ok)
        guard isFocused, sent.focus == focusSerial, sent.privacyTurn == privacyTurn else { return }
        if let context { self.context = context }
        guard sent.read, let then = fieldReads.removeValue(forKey: push) else { return }
        then(context)
    }

    func readField(id: Int, focus: Int) {
        guard id < 0 else { return ghostPaused { $0.readNow(id: id, focus: focus) } }
        readNow(id: id, focus: focus)
    }

    private func readNow(id: Int, focus: Int) {
        askField { [weak self] context in
            guard let self, let context, !field.keepsNothing, context.selText.isEmpty else { return }
            ghostShowing.stands(at: FieldStanding(context))
            act(from: .async, ghost: .confirmed) { input.handle(.field(told(context), id: id, focus: focus)).outputs }
        }
    }

    func readConversation(focus: Int, parts: ConversationRead.Parts) {
        let asked = focusSerial
        host.readConversation(in: self, parts: parts) { [weak self] read in
            self?.whenAlive { [weak self] in
                guard let self, isFocused, focusSerial == asked, !textStaysHere else { return }
                guard parts.contains(.text) else { return deliver(.conversation(read, focus: focus)) }
                askField { [weak self] context in
                    var read = read
                    read.before = context?.before
                    self?.deliver(.conversation(read, focus: focus))
                }
            }
        }
    }
}
