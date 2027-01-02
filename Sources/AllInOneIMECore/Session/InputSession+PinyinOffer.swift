import Foundation

struct PinyinOfferField {
    struct Offer: Equatable {
        var letters: String
        var chinese: String
        var shownAt: TimeInterval
    }

    static let pause: TimeInterval = 0.25
    static let firstReading = -(1 << 40)
    var typed = TypedPinyin()
    var sinceDeletion = TypedPinyin()
    var earlier = TypedEarlier()
    var offer: Offer?
    var token = 0
    var reading: Int?
    var pageAsked: (focus: Int, id: Int)?
    var declined: Set<String> = []
    var convert: (TypedPinyin) -> (letters: String, chinese: String)? = { _ in nil }

    var runs: [TypedPinyin] {
        let typedOver = [typed.sinceFirstPinyin, typed.sinceOtherText ?? typed]
        return ([typed, typed.sinceEnglish] + typedOver + [sinceDeletion, sinceDeletion.sinceEnglish]).reduce(into: []) { runs, run in
            if run.letters.count > TypedPinyin.fewestSyllables, !runs.contains(run) { runs.append(run) }
        }
    }

    mutating func inserted(_ text: String) {
        earlier.typed(text)
        typed.typed(text)
        sinceDeletion.typed(text)
    }

    mutating func deleted() {
        typed.backspace()
        sinceDeletion.moved()
    }

    mutating func moved() {
        earlier.keep(typed)
        (typed, sinceDeletion) = (TypedPinyin(), TypedPinyin())
    }

    mutating func forget() { (typed, sinceDeletion, earlier) = (TypedPinyin(), TypedPinyin(), TypedEarlier()) }
}

extension InputSession {
    func pinyinOfferWants(for key: KeyEvent) -> FieldContext.Parts {
        pinyinOffer.offer != nil && key.key == .tab ? .selectedRange : []
    }

    func pinyinOfferBeforeKey(_ event: KeyEvent, _ context: FieldContext) -> Bool? {
        (pinyinOffer.token, pinyinOffer.reading) = (pinyinOffer.token + 1, nil)
        guard let offer = pinyinOffer.offer else { return nil }
        let shownFor = services.uptime() - offer.shownAt
        pinyinOfferEnded()
        guard pinyinOfferIsOn() else { return nil }
        if caretMayHaveMoved(within: shownFor) {
            pinyinOffer.moved()
            return nil
        }
        if Autocomplete.tab(event, shownFor: shownFor) == .accept { return pinyinOfferTaken(offer, context) }
        if event.key == .escape, event.modifiers.subtracting(.capsLock).subtracting(.sides).isEmpty {
            emit(.rowsTookKey)
            pinyinOffer.declined.insert(Self.declinedKey(offer.letters))
            return true
        }
        return nil
    }

    func pinyinOfferAfterKey(_ key: KeyEvent, handled: Bool, inserted: String) {
        guard pinyinOfferIsOn() else {
            pinyinOfferLeft()
            return pinyinOffer.forget()
        }
        pinyinOffer.earlier.follow(focus: fieldSession)
        let plain = key.modifiers.subtracting(.capsLock).subtracting(.sides).isDisjoint(with: [.command, .control, .option])
        if !inserted.isEmpty {
            pinyinOffer.inserted(inserted)
        } else if key.key == .backspace, plain, !handled {
            pinyinOffer.deleted()
        } else if Self.movesTheCaret(key) {
            pinyinOffer.moved()
        } else if key.key.modifierKind == nil {
            pinyinOffer.forget()
        }
        guard !pinyinOffer.runs.isEmpty || pinyinOffer.earlier.goesOn(in: pinyinOffer.typed), pinyinOfferApplies(in: currentField) else {
            return
        }
        emit(.startTimer(.pinyinOffer(pinyinOffer.token), after: PinyinOfferField.pause))
    }

    private static func movesTheCaret(_ key: KeyEvent) -> Bool {
        switch key.key {
        case .arrow, .backspace, .forwardDelete, .escape: true
        default: false
        }
    }

    public static func isForTypedPinyin(reading id: Int) -> Bool { id <= PinyinOfferField.firstReading }

    public func pinyinOfferAsksThePage(_ id: Int) -> Bool {
        guard id == pinyinOffer.reading, passwordField != .yes, passwordField != .no, currentField.chromiumBrowser, !secureInputActive(),
            pinyinOffer.pageAsked?.focus != fieldSession
        else { return false }
        pinyinOffer.pageAsked = (fieldSession, id)
        return true
    }

    func pinyinOfferFieldRead(_ context: FieldContext, id: Int) {
        if id == pinyinOffer.reading { return pinyinOfferRead(context) }
        guard id == pinyinOffer.pageAsked?.id, passwordField == .no,
            services.uptime() - autocomplete.keyAt >= PinyinOfferField.pause
        else { return }
        pinyinOfferDue(pinyinOffer.token)
    }

    func pinyinOfferDue(_ token: Int) {
        guard token == pinyinOffer.token, pinyinOffer.offer == nil, pinyinOfferMayShow(),
            pinyinOffer.runs.contains(where: { pinyinOfferFound($0) != nil }) || pinyinOffer.earlier.goesOn(in: pinyinOffer.typed)
        else {
            return
        }
        let id = PinyinOfferField.firstReading - token
        pinyinOffer.reading = id
        emit(.readField(id: id, focus: fieldSession))
    }

    func pinyinOfferRead(_ context: FieldContext) {
        pinyinOffer.reading = nil
        guard context.read.contains(.secure), !context.secure, !fieldMayNotBeRead(), pinyinOfferMayShow(),
            context.selectedRange?.isEmpty == true, let text = context.text, text.after.first.map({ $0.isLetter || $0.isNumber }) != true,
            let standing = pinyinOffer.typed.standing(
                in: text.before, isAllOfIt: context.selectedRange?.lowerBound == text.before.utf16.count,
                earlier: pinyinOffer.earlier),
            let found = pinyinOfferFound(standing)
        else { return }
        autocompleteLeft(.unseen, keepingPinyin: true)
        pinyinOffer.offer = .init(
            letters: String(text.before.suffix(found.letters.count)), chinese: found.chinese, shownAt: services.uptime())
        let (typed, earlier) = (pinyinOffer.typed.letters.count, pinyinOffer.earlier.count)
        log.notice("typed pinyin: Chinese offered (\(found.letters.count) letters; typed \(typed), \(earlier) before the caret moved)")
        emit(
            .offer(
                SessionOffer(
                    kind: .chinese, text: Self.pinyinOfferText(found.chinese), textFollows: !Autocomplete.isBlankToTheLineEnd(text.after))))
    }

    private func pinyinOfferFound(_ typed: TypedPinyin) -> (letters: String, chinese: String)? {
        pinyinOffer.convert(typed).flatMap { pinyinOffer.declined.contains(Self.declinedKey($0.letters)) ? nil : $0 }
    }

    func offerNotShown(_ text: String) {
        autocompleteNotShown(text)
        pinyinOfferNotShown(text)
    }

    private func pinyinOfferNotShown(_ text: String) {
        guard let offer = pinyinOffer.offer, Self.pinyinOfferText(offer.chinese) == text else { return }
        log.notice("typed pinyin: no room to show the offer")
        pinyinOfferEnded()
    }

    func pinyinOfferLeft() {
        pinyinOfferEnded()
        (pinyinOffer.token, pinyinOffer.reading) = (pinyinOffer.token + 1, nil)
        pinyinOffer.moved()
    }

    private func pinyinOfferEnded() {
        guard pinyinOffer.offer != nil else { return }
        pinyinOffer.offer = nil
        emit(.offer(nil))
    }

    private func pinyinOfferTaken(_ offer: PinyinOfferField.Offer, _ context: FieldContext) -> Bool {
        emit(.rowByKey)
        pinyinOffer.forget()
        guard let caret = context.selectedRange, caret.isEmpty, caret.lowerBound >= offer.letters.utf16.count else {
            log.notice("typed pinyin: the field told no caret; nothing replaced")
            return true
        }
        emit(.checkNextReplace(ReplacementCheck(expected: offer.letters, otherwise: "")))
        emit(.replace(offer.chinese, range: caret.lowerBound - offer.letters.utf16.count..<caret.lowerBound))
        lastTyped.forget()
        followEnglishInserted(offer.chinese)
        suggestionsBoundary()
        autocompleteForgetTyped()
        log.notice("typed pinyin: \(offer.letters.count) letters turned into Chinese")
        pinyinOfferSwitches()
        return true
    }

    private func pinyinOfferSwitches() {
        let before = composer.input
        composer.setInput(.language(.chinese))
        guard composer.input != before else { return }
        perform([.inputLanguageChanged(.chinese), .notice(composer.messages.mode(.chinese))])
        learningSwitched(from: before)
    }

    private func pinyinOfferIsOn() -> Bool { services.loadSettings().tries(.pinyinOffer) }

    private func pinyinOfferMayShow() -> Bool {
        pinyinOfferApplies(in: currentField) && !nothingLeavesDevice() && !suggestionsHoldTheCaret && !clipboard.shown
            && !composer.wantsPanel && composer.voice == .off
    }

    private func pinyinOfferApplies(in current: FieldInfo) -> Bool {
        guard composer.input == .language(.english), !composer.isComposing, composer.translateMode == nil, engine != nil,
            !current.textStaysHere, !EnglishWords.isRemote(current.app), !CodeEditors.contains(current.app)
        else { return false }
        let config = services.loadSettings()
        return config.tries(.pinyinOffer) && config.inputLanguages.contains(.chinese) && config.typedPinyin == .full
    }

    private static func pinyinOfferText(_ chinese: String) -> String {
        InterfaceWords(language: UIText.language).tr("转成中文：\(chinese)", "Turn into Chinese: \(chinese)")
    }

    private static func declinedKey(_ letters: String) -> String { TypedPinyin.plain(letters).lowercased().filter { $0 != " " } }
}
