import AllInOneIMECore
import Foundation

struct ConversationInput {
    static let rereadDelay: TimeInterval = 1

    var turn = 0
    var key: String?
    var remembers = false
    var decides = false
    var typed = false
    var rereads = false
    var held = false
    var carriedFrom: Input?
}

extension ComposerSession {
    private var followsConversation: Bool {
        isFocused && !field.keepsNothing && !host.runsWhatIsTyped(self) && !textStaysHere && !composer.coding
            && composer.inputLanguages.count > 1 && host.learnedHabits != nil
    }

    func askField(then: @escaping (WireContext?) -> Void) {
        guard let id = askField() else { return then(nil) }
        fieldReads[id] = then
    }

    func fieldAnswered(_ context: WireContext?, _ read: UInt32?) {
        if let read, let then = fieldReads.removeValue(forKey: read) { then(context) }
    }

    func conversationFocused() {
        fieldReads = [:]
        conversation = ConversationInput(turn: conversation.turn + 1, decides: true, carriedFrom: conversation.carriedFrom)
        if followsConversation { readConversation() }
    }

    func conversationFieldChanged() {
        fieldReads = [:]
        if !conversation.typed { conversationFocused() }
    }

    private func readConversation() {
        let turn = conversation.turn
        host.readConversation(in: self) { [weak self] read in
            self?.whenAlive { [weak self] in
                guard let self, conversation.turn == turn, followsConversation else { return }
                conversationRead(read)
            }
        }
    }

    private func conversationRead(_ read: ConversationRead) {
        let key = AutoLanguage.conversationKey(app: field.app, title: read.title, name: read.name, salt: host.conversationSalt)
        let another = key != conversation.key
        (conversation.key, conversation.remembers, conversation.rereads) = (key, key != nil && read.titleIsSpecific, false)
        if conversation.held {
            conversation.held = false
            rememberInput()
        }
        guard conversation.decides || another, !conversation.typed else { return }
        conversation.decides = false
        let turn = conversation.turn
        askField { [weak self] context in
            if let self, conversation.turn == turn, followsConversation { chooseInput(before: context?.before) }
        }
    }

    private func chooseInput(before: String?) {
        guard !conversation.typed, !composer.isComposing, !composer.wantsPanel else { return }
        let remembered = conversation.remembers ? host.learnedHabits?.conversationLanguage(conversation.key) : nil
        let decision = AutoLanguage.decision(
            before: before, remembered: remembered, messages: nil, among: composer.inputLanguages)
        guard let target = decision.map({ Input.language($0.language) }) ?? conversation.carriedFrom, target != composer.input,
            let language = target.language
        else { return }
        let was = conversation.carriedFrom ?? composer.input
        conversation.carriedFrom = decision == nil || target == was ? nil : was
        log("session \(sid): the field's input switched (\(decision?.signal.rawValue ?? "as the app starts"))")
        run(from: .async) { composer in
            composer.setInput(target)
            return [.inputLanguageChanged(language), .notice(composer.messages.mode(language))]
        }
    }

    func conversationSwitched() {
        (conversation.typed, conversation.carriedFrom) = (true, nil)
        if conversation.decides { conversation.held = true }
        rememberInput()
    }

    func conversationAfterKey(_ key: KeyEvent, handled: Bool, inserted: Bool) {
        if inserted {
            conversation.typed = true
            return rememberInput()
        }
        guard !handled, key.printableText == nil, !InputSession.movesInField(key), followsConversation else { return }
        conversation.typed = false
        guard conversation.key != nil else { return }
        conversation.rereads = true
        conversation.turn += 1
        let turn = conversation.turn
        host.later(ConversationInput.rereadDelay) { [weak self] in
            self?.whenAlive { [weak self] in
                guard let self, conversation.turn == turn, followsConversation else { return }
                readConversation()
            }
        }
    }

    private func rememberInput() {
        guard !field.keepsNothing else { return }
        guard !conversation.rereads else { return conversation.held = true }
        guard conversation.remembers, let key = conversation.key, let language = composer.input.language else { return }
        host.learnedHabits?.conversationTyped(key, in: language)
    }
}
