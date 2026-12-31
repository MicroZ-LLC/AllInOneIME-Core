import Foundation

struct AutocompleteField {
    struct Suggestion {
        var text: String
        var shownAt: TimeInterval
        var hidden = false
        var typed = 0
        var kept: Autocomplete.Cache.Entry?
        var answer: InlineAnswer.Kind?
        var mayBeUnfinished = false
        var promise: PromiseReminder.Found?
        var isAIs: Bool { answer == nil && promise == nil }
    }

    struct Taken {
        var at: TimeInterval
        var characters: Int
        var answer: InlineAnswerTaken?
    }

    var suggestion: Suggestion?
    var active = false
    var pause = 0
    var pauseStarted: TimeInterval = 0
    var reading: Int?
    var asked: Int?
    var request: Autocomplete.Context?
    var askedAt: TimeInterval = 0
    var typed = Autocomplete.Typed()
    var typedAt: TimeInterval = 0
    var keyAt: TimeInterval = 0
    var keyWatch = 0
    var taken: Taken?
    var told: FieldText?
    var readsForAnswer = false, readsWithoutAI: Int?, readsBesideSuggestion: Int?
    var typedAfterMoney: String?
    var answersWaitForRoute: (pause: Int, before: String, seen: Date?)?
    var typedFromLineStart = false, sinceKey = SinceKey()
    var warmed = false
    var known: (text: FieldText, readAt: TimeInterval, followedAt: TimeInterval)?
    static let knownFor: TimeInterval = 3
    static let stillBeforeRead: TimeInterval = 1
    static let keyMargin: TimeInterval = 0.05, mostReadsAgain = 3
    var keyOpen = false
    var fastRoute: Autocomplete.Route??
    var routeLookup = 0
    var promise = PromiseField()
}

extension InputSession {
    enum SuggestionEnd {
        case accepted
        case typedThrough
        case dismissed
        case ignored
        case unseen
    }

    func autocompleteMayRun() -> Bool {
        autocompleteRoute(services.loadSettings()) != nil && autocompleteMayShow()
    }

    func autocompleteMayShow() -> Bool {
        guard !suggestionsHoldTheCaret else { return false }
        let config = services.loadSettings()
        guard Autocomplete.isOn(in: app, config: config, stopped: services.autocomplete.stopped(in: app))
        else { return false }
        let info = FieldInfo(app: app, terminal: terminal, secure: field.secure)
        return Autocomplete.blocker(
            in: info, secureInput: fieldIsPrivate(unknown: false), config: config, composing: composer.isComposing,
            translating: composer.translateMode != nil) == nil
    }

    func autocompleteFocused() {
        pinyinOfferLeft()
        autocompleteEnded(.unseen)
        currencyNotTaken()
        let (pause, lookup, settled) = (autocomplete.pause + 1, autocomplete.routeLookup, autocomplete.promise.settled)
        autocomplete = AutocompleteField()
        (autocomplete.pause, autocomplete.routeLookup, autocomplete.promise.settled) = (pause, lookup, settled)
        tasks.cancel(.autocomplete)
        let config = services.loadSettings()
        autocompleteTakeSettings(config)
    }

    func autocompleteTakeSettings(_ config: Config) {
        let info = FieldInfo(app: app, terminal: terminal, secure: field.secure)
        autocomplete.active =
            Autocomplete.isOn(in: app, config: config, stopped: false)
            && Autocomplete.blocker(in: info, secureInput: false, config: config, composing: false, translating: false) == nil
        if !autocomplete.active { (autocomplete.known, autocomplete.sinceKey) = (nil, .init()) }
        autocompleteLookUpRoute(config)
    }

    func autocompleteLeft(_ end: SuggestionEnd, keepingPinyin: Bool = false) {
        if !keepingPinyin { pinyinOfferLeft() }
        autocompleteEnded(end)
        currencyNotTaken()
        autocomplete.pause += 1
        autocompleteForgetTyped()
        (autocomplete.known, autocomplete.answersWaitForRoute, autocomplete.sinceKey) = (nil, nil, .init())
        tasks.cancel(.autocomplete)
    }

    func autocompleteBeforeKey(_ event: KeyEvent) -> Bool? {
        if autocomplete.keyOpen { autocomplete.known = nil }
        (autocomplete.keyOpen, autocomplete.keyAt, autocomplete.sinceKey) = (true, services.uptime(), .init())
        autocomplete.told = autocomplete.active ? autocompleteTextTold() : nil
        guard autocomplete.active || autocomplete.suggestion != nil || autocomplete.taken != nil else { return nil }
        let now = services.uptime()
        if let taken = autocomplete.taken, now - taken.at <= Autocomplete.undoWindow, Self.isUndo(event) {
            autocompleteTakenBack(taken)
        }
        autocomplete.taken = nil
        autocomplete.pause += 1
        (autocomplete.reading, autocomplete.asked, autocomplete.promise.waited) = (nil, nil, false)
        tasks.cancel(.autocomplete)
        guard let suggestion = autocomplete.suggestion, !suggestion.hidden else { return nil }
        if caretMayHaveMoved(within: now - suggestion.shownAt) {
            autocompleteEnded(.ignored)
            return nil
        }
        if let use = Autocomplete.tab(event, shownFor: now - suggestion.shownAt) {
            guard inlineAnswerStillStands(suggestion) else {
                autocompleteEnded(.unseen)
                return nil
            }
            guard use == .accept else {
                autocompleteEnded(.dismissed)
                return nil
            }
            emit(.rowByKey)
            if let promise = suggestion.promise { return promiseTaken(promise) }
            perform([.commit(suggestion.text)])
            suggestionsGhostTaken(suggestion.text)
            let answer = inlineAnswerTaken(suggestion)
            autocompleteEnded(.accepted)
            log.notice("autocomplete: suggestion taken (\(suggestion.text.count) characters)")
            autocomplete.typed.add(suggestion.text)
            autocomplete.typedAt = now
            autocomplete.taken = .init(at: now, characters: suggestion.typed + suggestion.text.count, answer: answer)
            autocomplete.keyOpen = false
            if suggestion.answer != .mail, suggestion.answer != .link { autocompleteSchedulePause() }
            return true
        }
        if event.key == .escape, event.modifiers.subtracting(.capsLock).subtracting(.sides).isEmpty {
            emit(.rowsTookKey)
            if let kept = suggestion.kept { services.autocomplete.reject(kept) }
            promiseSettled(suggestion.promise)
            autocompleteEnded(.dismissed)
            autocomplete.keyOpen = false
            return true
        }
        if suggestion.promise != nil { autocompleteEnded(.dismissed) }
        return nil
    }

    static func isUndo(_ event: KeyEvent) -> Bool {
        let modifiers = event.modifiers.subtracting(.capsLock).subtracting(.sides)
        return (modifiers == .command || modifiers == .control) && event.charactersIgnoringModifiers.lowercased() == "z"
    }

    private func autocompleteReadyForKey() -> Bool {
        guard autocomplete.active else { return false }
        if passwordField == .yes || fieldTextStaysHere { autocompleteLeft(.unseen); return false }
        return true
    }

    func autocompleteAfterKey(_ key: KeyEvent, handled: Bool, inserted: String) {
        guard autocompleteReadyForKey() else { return }
        autocompleteFollow(key, handled: handled)
        let now = services.uptime()
        if key.printableText != nil, key.modifiers.isDisjoint(with: [.command, .control]) { services.autocomplete.keyTyped(at: now) }
        if !autocomplete.typed.text.isEmpty, caretMayHaveMoved(within: now - autocomplete.typedAt) { autocompleteForgetTyped() }
        if !inserted.isEmpty {
            autocomplete.typed.add(inserted)
            autocomplete.typedAt = now
        } else if !handled {
            let plain = key.modifiers.subtracting(.capsLock).subtracting(.sides).isDisjoint(with: [.command, .control, .option])
            if key.key == .backspace, plain {
                autocompleteBackspace()
            } else if key.key.modifierKind == nil {
                autocompleteForgetTyped(by: key)
            }
        }
        if composer.isComposing { return autocompleteHeldBack(.dismissed) }
        let seen = services.currencyRates.current(now: Platform.current.clock.now)?.fetchedAt
        defer { inlineAnswerLooksUp(after: inserted, seen: seen) }
        if inlineAnswerAfterKey(inserted) || promiseAfterKey(inserted) { return }
        if var suggestion = autocomplete.suggestion {
            if !inserted.isEmpty, suggestion.text.hasPrefix(inserted), autocompleteMayRun() {
                suggestion.text.removeFirst(inserted.count)
                suggestion.typed += inserted.count
                if suggestion.hidden { (suggestion.hidden, suggestion.shownAt) = (false, now) }
                autocomplete.suggestion = suggestion
                if suggestion.text.isEmpty { autocompleteEnded(.typedThrough) } else { emit(.ghost(suggestion.text)) }
                return
            }
            autocompleteEnded(.dismissed)
        }
        guard !inserted.isEmpty, autocompleteMayRun() else { return }
        if let kept = autocompleteKeptAtOnce() {
            autocomplete.pauseStarted = now
            log.notice("autocomplete: a kept suggestion up on the key")
            autocompleteShow(kept.rest, kept: kept.entry, fromCache: true)
            return
        }
        autocompleteSchedulePause()
    }

    func autocompleteFollow(_ output: SessionOutput) {
        guard var known = autocomplete.known else { return }
        switch output {
        case let .commit(text), let .commitAfterKey(text):
            known.text.before = String((known.text.before + text).suffix(Autocomplete.beforeLimit))
            autocomplete.known = known
        case .replace, .checkNextReplace, .typeOut, .moveCaret, .platform:
            autocomplete.known = nil
        default:
            break
        }
    }

    private func autocompleteFollow(_ key: KeyEvent, handled: Bool) {
        autocomplete.keyOpen = false
        guard var known = autocomplete.known else { return }
        let now = services.uptime()
        guard now - known.followedAt <= AutocompleteField.knownFor else {
            autocomplete.known = nil
            return
        }
        known.followedAt = now
        guard !handled else {
            autocomplete.known = known
            return
        }
        let plain = key.modifiers.subtracting(.capsLock).subtracting(.sides).isDisjoint(with: [.command, .control, .option])
        if let text = key.printableText {
            known.text.before = String((known.text.before + text).suffix(Autocomplete.beforeLimit))
        } else if key.key == .backspace, plain, let last = known.text.before.last, last.unicodeScalars.count == 1 {
            known.text.before.removeLast()
        } else if key.key.modifierKind == nil {
            autocomplete.known = nil
            return
        }
        autocomplete.known = known
    }

    func autocompleteKeptAtOnce() -> (rest: String, entry: Autocomplete.Cache.Entry)? {
        guard let known = autocomplete.known else { return nil }
        guard !caretMayHaveMoved(within: services.uptime() - known.readAt) else {
            autocomplete.known = nil
            return nil
        }
        guard let request = Autocomplete.context(known.text) else { return nil }
        return autocompleteKept(for: request)
    }

    func autocompleteSchedulePause() {
        let base = (autocompleteRoute(services.loadSettings()) ?? .cloud(.hosted)).pause
        autocomplete.pause += 1
        autocomplete.pauseStarted = services.uptime()
        emit(.startTimer(.autocomplete(autocomplete.pause), after: services.autocomplete.pause(base, in: app)))
    }

    func autocompletePaused(_ token: Int) {
        guard token == autocomplete.pause, (autocomplete.suggestion != nil) == (token == autocomplete.readsBesideSuggestion) else { return }
        if autocomplete.promise.waited, autocompleteMayShow() { return promiseReadField() }
        guard autocompleteMayRun() || autocomplete.readsWithoutAI == token && autocompleteMayShow() else { return }
        (autocomplete.reading, autocomplete.readsForAnswer) = (token, false)
        emit(.readField(id: token, focus: fieldSession))
    }

    func autocompleteRead(_ context: FieldContext, id: Int) {
        guard id == autocomplete.reading, id == autocomplete.pause else { return }
        let (readsForAnswer, suggested) = (autocomplete.readsForAnswer, autocomplete.suggestion)
        (autocomplete.reading, autocomplete.readsForAnswer) = (nil, false)
        guard autocompleteReadCounts(id, forAnswer: readsForAnswer, beside: suggested) else { return }
        guard context.read.contains(.secure), !context.secure else { return }
        if passwordField == .yes {
            autocompleteForgetTyped()
            log.notice("autocomplete: a password field; off in it")
            return
        }
        guard autocompleteMayShow() else { return }
        let text = context.read.contains(.text) ? context.text : nil
        let selection = context.read.contains(.selectedRange) ? context.selectedRange : nil
        let isUnsure = inlineAnswerMayBeWrong(text, selection)
        if isUnsure, inlineAnswerReadsAgain(text, forAnswer: readsForAnswer, beside: suggested) { return }
        autocompleteKnows(isUnsure ? nil : text, selection, atAPause: !readsForAnswer)
        let typed = caretMayHaveMoved(within: services.uptime() - autocomplete.typedAt) ? "" : autocomplete.typed.text
        let line = isUnsure ? nil : text.map(withKeysItLacks) ?? autocompleteTypedLine(typed, caret: selection?.lowerBound)
        guard !services.keyPressedWithin(services.uptime() - autocomplete.keyAt - AutocompleteField.keyMargin) else {
            autocompleteForgetTyped()
            return log.notice("autocomplete \(id): a key only the app saw since the last one typed; not asked")
        }
        if !readsForAnswer, !caretMayHaveMovedSinceKey(), selection?.isEmpty != false, let line,
            Autocomplete.isBlankToTheLineEnd(line.after)
        {
            inlineAnswerLooksUp(before: line.before, seen: services.currencyRates.current(now: Platform.current.clock.now)?.fetchedAt)
        }
        if selection?.isEmpty != false, let line, inlineAnswerRead(line) || suggested == nil && promiseRead(line) { return }
        if suggested?.answer == .currency { autocompleteEnded(.unseen) }
        guard !readsForAnswer, suggested == nil, autocompleteMayRun(),
            let request = Autocomplete.context(text, selection: selection, typed: typed)
        else { return }
        if text == nil { log.notice("autocomplete \(id): the field told no text; what was typed since the focus stands in") }
        if let kept = autocompleteKept(for: request) {
            autocompleteShow(kept.rest, kept: kept.entry, fromCache: true)
            return
        }
        autocomplete.asked = id
        (autocomplete.request, autocomplete.askedAt) = (request, services.uptime())
        services.autocomplete.count { $0.asked += 1 }
        log.notice("autocomplete \(id): asked (\(request.before.count) + \(request.after.count) characters)")
        tasks.autocomplete(request, app: app, id: id, converter: services.converter, messages: autocompleteMessagesReader())
    }

    func autocompleteAnswered(_ result: Result<Autocomplete.Answer, any Error>, request: Int) {
        guard autocomplete.asked == request, request == autocomplete.pause else { return }
        autocomplete.asked = nil
        switch result {
        case let .failure(error):
            services.autocomplete.count { $0.failed += 1 }
            log.notice("autocomplete \(request): no suggestion (\(errorKind(error)))")
        case let .success(answer):
            if answer.inputTokens != nil || answer.outputTokens != nil {
                services.autocomplete.count {
                    $0.cloudInputTokens = $0.cloudInputTokens.saturatingAdding(answer.inputTokens ?? 0)
                    $0.cloudOutputTokens = $0.cloudOutputTokens.saturatingAdding(answer.outputTokens ?? 0)
                }
            }
            guard let text = answer.text else {
                log.notice("autocomplete \(request): nothing to suggest")
                return
            }
            let asked = autocomplete.request ?? Autocomplete.Context(before: answer.before)
            let kept = Autocomplete.Cache.Entry(text, for: asked, in: app)
            guard services.autocomplete.keep(kept, forLater: answer.messages == 0 && !autocompleteTakesMessages()) else {
                log.notice("autocomplete \(request): the suggestion waved away again")
                return
            }
            guard autocomplete.suggestion == nil, autocompleteMayRun() else { return }
            let waited = services.uptime() - autocomplete.askedAt
            guard !autocompleteUserMoved(within: waited) else {
                return log.notice("autocomplete \(request): a click, a scroll or a key since it was asked; not shown")
            }
            guard waited <= answer.route.late else {
                services.autocomplete.count { $0.late += 1 }
                log.notice("autocomplete \(request): too late (\(Int(waited * 1000)) ms)")
                return
            }
            autocompleteShow(text, kept: kept, fromCache: false)
        }
    }

    func autocompleteShow(_ text: String, kept: Autocomplete.Cache.Entry, fromCache: Bool) {
        let now = services.uptime()
        autocomplete.suggestion = AutocompleteField.Suggestion(text: text, shownAt: now, kept: kept)
        let waited = now - autocomplete.pauseStarted
        services.autocomplete.count { $0.shown(text, after: waited, fromCache: fromCache) }
        emit(.ghost(text))
        autocompleteWatchKeys()
    }

    func autocompleteNotShown(_ text: String) {
        guard let suggestion = autocomplete.suggestion, !suggestion.hidden, suggestion.text == text else { return }
        log.notice("autocomplete: no room to show the suggestion")
        autocompleteEnded(.unseen)
    }

    func autocompleteEnded(_ end: SuggestionEnd) {
        guard let suggestion = autocomplete.suggestion else { return }
        autocomplete.suggestion = nil
        if !suggestion.hidden { emit(suggestion.promise == nil ? .ghost(nil) : .offer(nil)) }
        guard end != .unseen else { return }
        if let promise = suggestion.promise { return promiseEnded(promise, taken: end == .accepted) }
        if let kind = suggestion.answer { return inlineAnswerEnded(kind, taken: end == .accepted) }
        services.autocomplete.count { metrics in
            switch end {
            case .accepted:
                metrics.accepted += 1
                metrics.acceptedCharacters += suggestion.typed + suggestion.text.count
            case .typedThrough:
                metrics.typedThrough += 1
                metrics.acceptedCharacters += suggestion.typed
            case .dismissed, .ignored:
                metrics.dismissed += 1
                metrics.acceptedCharacters += suggestion.typed
            case .unseen:
                break
            }
        }
        guard let app else { return }
        let mayStop = autocompleteMayStop(in: app)
        guard services.autocomplete.learn({ $0.record(end == .accepted || end == .typedThrough, in: app, mayStop: mayStop) }) else {
            return
        }
        autocompleteStopped(in: app)
    }

    private func autocompleteMayStop(in app: String) -> Bool {
        services.loadSettings().profile(for: app)?.autocomplete == nil
    }

    func autocompleteTakenBack(_ taken: AutocompleteField.Taken) {
        if let answer = taken.answer { return inlineAnswerTakenBack(answer) }
        services.autocomplete.count { metrics in
            metrics.accepted -= 1
            metrics.undone += 1
            metrics.dismissed += 1
            metrics.acceptedCharacters -= taken.characters
        }
        log.notice("autocomplete: ⌘Z right after a suggestion went in: not taken after all")
        guard let app else { return }
        let mayStop = autocompleteMayStop(in: app)
        guard services.autocomplete.learn({ $0.takenBack(in: app, mayStop: mayStop) }) else { return }
        autocompleteStopped(in: app)
    }

    private func autocompleteStopped(in app: String) {
        services.autocomplete.count { $0.stoppedApps += 1 }
        log.notice("autocomplete stopped in an app: none of its last \(Autocomplete.Learning.window) suggestions was taken")
        say(AutocompleteMessages(language: UIText.language).stopped(in: services.appName(app) ?? app), long: true)
    }
}
