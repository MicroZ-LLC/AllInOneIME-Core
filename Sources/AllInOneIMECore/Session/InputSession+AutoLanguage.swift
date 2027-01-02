import Foundation

struct AutoLanguageField {
    var asked = -1
    var parts: ConversationRead.Parts = []
    var conversation: String?
    var titleKey: String?
    var named = false
    var remembers = false
    var read = false
    var typed = false
    var typedCount = 0
    var typedAtAsk = 0
    var userSwitched = false
    var switchCount = 0
    var switchedAtAsk = 0
    var rereadPending = false
    var held = false
    var token = 0
    var before: String?
    var carried = false
    var mixed = MixedSpacingTracker()
    var caretText = CaretText()
    var writes = FieldWrites()
}

extension InputSession {
    static let conversationRereadDelay: TimeInterval = 1.0

    var autoLanguageApplies: Bool {
        guard !secureInputActive(), passwordField != .yes, !field.terminal, !EnglishWords.isRemote(field.app),
            composer.engine != nil, !composer.coding, appliedDefaultInput != .code
        else { return false }
        return composer.inputLanguages.count > 1
    }

    func autoLanguageFocused() {
        let carried = autoLanguage.carried
        autoLanguage = AutoLanguageField()
        if carried, let start = inputOfLostEngine?.applied { inputOfLostEngine?.input = start }
        followBefore()
        guard autoLanguageApplies else { return }
        if carried, let start = appliedDefaultInput, start != composer.input, !composer.isComposing {
            composer.setInput(start)
            emit(.keyboardLayout)
        }
        if field.tellsNoField || field.textStaysHere { return }
        if passwordField == .no {
            askConversation([.title, .text, .messages])
        }
    }

    public func fieldChanged(_ info: FieldInfo) -> [SessionOutput] {
        let (typed, userSwitched) = (autoLanguage.typed, autoLanguage.userSwitched && !field.keepsNothing)
        return collect {
            _ = handle(.focus(info))
            (autoLanguage.typed, autoLanguage.userSwitched) = (typed, userSwitched)
        }
    }

    func autoLanguagePasswordTold() {
        guard autoLanguage.asked != fieldSession, autoLanguageApplies, !field.textStaysHere, !field.tellsNoField else { return }
        switch passwordField {
        case .no?: askConversation([.title, .text, .messages])
        case .unknown?: askConversation([.title])
        default: break
        }
    }

    private func askConversation(_ parts: ConversationRead.Parts) {
        autoLanguage.asked = fieldSession
        autoLanguage.parts = parts
        autoLanguage.typedAtAsk = autoLanguage.typedCount
        emit(.readConversation(focus: fieldSession, parts: parts))
    }

    func conversationRead(_ read: ConversationRead, focus: Int) {
        guard focus == fieldSession, autoLanguage.asked == focus, autoLanguageApplies else { return }
        let rereadPending = autoLanguage.rereadPending
        autoLanguage.rereadPending = false
        let parts = autoLanguage.parts, titled = parts.contains(.title) && !read.inToolbar, salt = conversationSalt
        let key = titled ? AutoLanguage.conversationKey(app: field.app, title: read.title, name: read.name, salt: salt) : nil
        let titleKey = titled ? AutoLanguage.conversationKey(app: field.app, title: read.title, salt: salt) : nil
        let before = parts.contains(.text) ? read.before : nil
        if autoLanguage.read {
            let switched = rereadPending && autoLanguage.switchCount != autoLanguage.switchedAtAsk
            defer { rememberHeld() }
            guard rereadDecides(key: key, titleKey: titleKey, read: read, before: before, switched: switched) else { return }
        } else if autoLanguage.typed {
            autoLanguage.read = true
            takeConversation(key, titleKey: titleKey, read: read)
            if autoLanguage.userSwitched { rememberConversationLanguage() }
            return
        }
        autoLanguage.read = true
        autoLanguage.typed = false
        takeConversation(key, titleKey: titleKey, read: read)
        if let before {
            setBefore(before)
            autoLanguage.caretText.started(after: before)
            followBefore()
        }
        if autoLanguage.userSwitched { return rememberConversationLanguage() }
        guard !composer.isComposing else { return }
        let remembered = autoLanguage.remembers ? services.learned.conversationLanguage(key) : nil
        let messages = parts.contains(.messages) && !read.inToolbar ? read.messages : nil
        let decision = AutoLanguage.decision(
            before: before, remembered: remembered, messages: messages,
            among: composer.inputLanguages)
        let answer = decision.map { "an answer (\($0.signal.rawValue), \($0.language.rawValue);" } ?? "no answer ("
        log.notice(
            "auto language: \(answer) title \(key == nil ? "none" : "read"), name \(read.name == nil ? "none" : "found"), \(autoLanguage.remembers ? "remembered" : "not remembered"), \(before?.count ?? -1) characters before, \(messages?.count ?? -1) of messages)"
        )
        guard let target = decision.map({ Input.language($0.language) }) ?? (autoLanguage.carried ? appliedDefaultInput : nil) else {
            return
        }
        switchAutomatically(to: target)
    }

    private func rereadDecides(key: String?, titleKey: String?, read: ConversationRead, before: String?, switched: Bool) -> Bool {
        guard let key, key != autoLanguage.conversation else { return false }
        if titleKey == autoLanguage.titleKey, read.named != autoLanguage.named {
            if read.named { takeConversation(key, titleKey: titleKey, read: read) }
            return false
        }
        guard !switched, autoLanguage.typedCount == autoLanguage.typedAtAsk, before.map(\.isEmpty) ?? !autoLanguage.typed else {
            takeConversation(key, titleKey: titleKey, read: read)
            return false
        }
        autoLanguage.userSwitched = false
        return true
    }

    private func takeConversation(_ key: String?, titleKey: String?, read: ConversationRead) {
        (autoLanguage.conversation, autoLanguage.titleKey, autoLanguage.named) = (key, titleKey, read.named)
        autoLanguage.remembers = key != nil && (read.titleIsSpecific || read.named)
    }

    var conversationSalt: Data? {
        services.weekStats.countsApps ? services.weekStats.salt : nil
    }

    private func switchAutomatically(to target: Input) {
        guard target != composer.input, !composer.isComposing, let language = target.language else { return }
        composer.setInput(target)
        guard composer.input == target else { return }
        startingCorrection = StartingCorrection()
        autoLanguage.carried = target != appliedDefaultInput
        log.notice("auto language: the field's input switched")
        perform([.inputLanguageChanged(language), .notice(composer.messages.mode(language))])
    }

    func autoLanguageSwitched(from before: Input) {
        guard composer.input != before else { return }
        autoLanguage.userSwitched = true
        autoLanguage.carried = false
        autoLanguage.switchCount += 1
        rememberOrHold()
    }

    func autoLanguageAfterKey(_ key: KeyEvent, handled: Bool, inserted: String) {
        if !inserted.isEmpty {
            autoLanguagePut(inserted)
        } else {
            followMixedSpacing("")
        }
        if inserted.isEmpty, !handled, key.printableText == nil {
            if key.key == .backspace, Self.movesInField(key) {
                autoLanguage.mixed.backspace()
                autoLanguage.caretText.deletedBack()
            } else {
                autoLanguage.mixed.moved()
                autoLanguage.caretText.lost()
            }
            if key.key == .backspace, Self.movesInField(key), let known = knownBefore {
                setBefore(String(known.dropLast()))
            } else {
                setBefore(nil)
            }
            if key.key == .enter || key.key == .keypadEnter {
                autoLanguage.typed = false
                autoLanguage.caretText.lineStarted()
            }
            if !Self.movesInField(key) { rereadConversation(after: Self.conversationRereadDelay) }
        }
        dropCaretTextAfterWord()
        followBefore()
    }

    func autoLanguagePut(_ inserted: String) {
        autoLanguage.writes.followed(inserted)
        followMixedSpacing(inserted)
        autoLanguage.caretText.put(inserted)
        dropCaretTextAfterWord()
        autoLanguage.typed = true
        autoLanguage.typedCount += 1
        setBefore((knownBefore ?? "") + inserted)
        rememberOrHold()
    }

    public static func movesInField(_ key: KeyEvent) -> Bool {
        guard key.modifiers.isDisjoint(with: [.command, .option, .control]) else { return false }
        switch key.key {
        case .backspace, .forwardDelete, .arrow: return true
        default: return false
        }
    }

    func followKey(_ key: KeyEvent, handled: Bool, inserted: String, held: String, context: FieldContext) {
        suggestionsAfterKey(key, handled: handled, inserted: inserted, held: (held, composer.codeWord ?? ""), context: context)
        autocompleteAfterKey(key, handled: handled, inserted: inserted)
        autoLanguageAfterKey(key, handled: handled, inserted: inserted)
    }

    func forgetKnownText() {
        _ = englishWords?.mixed.takeCommit()
        autoLanguage.mixed.moved()
        autoLanguage.caretText.lost()
        setBefore(nil)
        followBefore()
    }

    func autoLanguageClicked() {
        forgetKnownText()
        autoLanguage.caretText.wasClicked()
        rereadConversation(after: Self.conversationRereadDelay)
    }

    private func rereadConversation(after delay: TimeInterval) {
        guard autoLanguage.read, autoLanguage.conversation != nil, autoLanguageApplies else { return }
        if !autoLanguage.rereadPending { (autoLanguage.rereadPending, autoLanguage.switchedAtAsk) = (true, autoLanguage.switchCount) }
        autoLanguage.token += 1
        emit(.startTimer(.autoLanguage(autoLanguage.token), after: delay))
    }

    func autoLanguageTimer(_ token: Int) {
        guard token == autoLanguage.token else { return }
        guard autoLanguage.asked == fieldSession, !composer.isComposing, autoLanguageApplies else {
            autoLanguage.rereadPending = false
            rememberHeld()
            return
        }
        autoLanguage.typedAtAsk = autoLanguage.typedCount
        emit(.readConversation(focus: fieldSession, parts: autoLanguage.parts))
    }

    private func rememberOrHold() {
        if autoLanguage.rereadPending { autoLanguage.held = true } else { rememberConversationLanguage() }
    }

    private func rememberHeld() {
        guard autoLanguage.held else { return }
        autoLanguage.held = false
        rememberConversationLanguage()
    }

    private func rememberConversationLanguage() {
        guard let key = autoLanguage.conversation, autoLanguage.remembers, !secureInputActive(), passwordField != .yes,
            let language = composer.input.language
        else { return }
        services.learned.conversationTyped(key, in: language)
    }

    var knownBefore: String? { autoLanguage.before }

    func setBefore(_ text: String?) {
        autoLanguage.before = text.map { String($0.suffix(AutoLanguage.scanned)) }
    }

    func caretPlaced(at index: Int) {
        perform(composer.placeCaret(atIndex: index))
        followBefore()
    }

    func followBefore() {
        guard let englishWords else { return }
        englishWords.mixed.wants = { [weak self] in self?.wantsMixedSpace($0) ?? false }
        if !composer.draft.isEmpty || composer.isLevelTwo {
            englishWords.englishBefore = false
            englishWords.spaceBefore = !composer.isInsideWord && AutoLanguage.spaceBefore(after: composer.textBeforeTyping)
        }
        guard !composer.isComposing else { return }
        let before = knownBefore
        englishWords.englishBefore = AutoLanguage.endsInEnglishWord(before)
        englishWords.spaceBefore = AutoLanguage.spaceBefore(after: before)
    }
}
