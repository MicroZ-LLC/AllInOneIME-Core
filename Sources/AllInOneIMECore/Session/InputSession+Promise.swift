import Foundation

struct PromiseField {
    struct NotTaken {
        var line: String
        var start: Int
        var before: Int
    }

    static let pause: TimeInterval = 0.6
    static let shortestPause: TimeInterval = 0.05
    var settled: Set<Int> = []
    var waited = false
    var mayRequest = false
    var notTaken: NotTaken?
}

extension InputSession {
    func promiseMayClose(with typed: String) -> Bool {
        PromiseReminder.closes(typed) && PromiseReminder.mayBePart(of: autocomplete.typed.text)
    }

    func promiseAfterKey(_ inserted: String) -> Bool {
        guard !inserted.isEmpty, autocompleteMayShow() else { return false }
        let known = inlineAnswerText(after: inserted)
        guard let found = promiseFound(in: known ?? FieldText(before: autocomplete.typed.text, after: "")) else {
            return known == nil && promiseMayBeInField()
        }
        promiseTakesDownSuggestion(typed: inserted)
        guard found.isClosed else {
            promiseWait(PromiseField.pause, mayRequest: true)
            return true
        }
        if known != nil { promiseShow(found) } else { promiseReadAtOnce() }
        return true
    }

    private func promiseMayBeInField() -> Bool {
        guard !autocompleteMayRun(), PromiseReminder.mayBePart(of: autocomplete.typed.text) else { return false }
        promiseWait(PromiseField.pause, mayRequest: false)
        return true
    }

    private func promiseTakesDownSuggestion(typed: String) {
        guard let suggestion = autocomplete.suggestion else { return }
        autocompleteEnded(suggestion.text == typed ? .typedThrough : suggestion.text.hasPrefix(typed) ? .unseen : .dismissed)
    }

    private func promiseWait(_ seconds: TimeInterval, mayRequest: Bool) {
        autocomplete.pause += 1
        (autocomplete.promise.waited, autocomplete.promise.mayRequest) = (true, mayRequest)
        emit(.startTimer(.autocomplete(autocomplete.pause), after: seconds))
    }

    private func promiseReadAtOnce() {
        autocomplete.pause += 1
        (autocomplete.promise.waited, autocomplete.promise.mayRequest) = (true, false)
        promiseReadField()
    }

    func promiseReadField() {
        (autocomplete.reading, autocomplete.readsForAnswer) = (autocomplete.pause, !autocomplete.promise.mayRequest)
        emit(.readField(id: autocomplete.pause, focus: fieldSession))
    }

    func promiseRead(_ text: FieldText?, typed: String) -> Bool {
        guard let text = text ?? (autocomplete.typedFromLineStart ? FieldText(before: typed, after: "") : nil),
              let found = promiseFound(in: text) else { return false }
        if autocomplete.promise.waited || found.isClosed {
            promiseShow(found)
        } else {
            let left = PromiseField.pause - (services.uptime() - autocomplete.pauseStarted)
            promiseWait(max(left, PromiseField.shortestPause), mayRequest: true)
        }
        return true
    }

    private func promiseFound(in text: FieldText) -> PromiseReminder.Found? {
        guard !services.autocomplete.learning.promisesStopped(in: app),
              let found = PromiseReminder.found(before: text.before, after: text.after, now: Platform.current.clock.now,
                                                calendar: ReminderParser.localCalendar, parse: services.parseReminder),
              !promiseIsSettled(found) else { return nil }
        return found
    }

    private func promiseShow(_ found: PromiseReminder.Found) {
        promiseGoesOn(found)
        let label = PromiseReminder.label(found.offer)
        autocomplete.suggestion = AutocompleteField.Suggestion(text: label, shownAt: services.uptime(), promise: found)
        log.notice("autocomplete: a reminder offered for a promise")
        emit(.offer(SessionOffer(kind: .reminder, text: label)))
    }

    func promiseTaken(_ promise: PromiseReminder.Found) -> Bool {
        promiseSettled(promise)
        autocompleteEnded(.accepted)
        autocomplete.keyOpen = false
        addToReminders(promise.offer.draft, from: .promise)
        return true
    }

    func promiseEnded(_ promise: PromiseReminder.Found, taken: Bool) {
        guard let app else { return }
        let before = services.autocomplete.learning.promisesNotTaken(in: app)
        services.autocomplete.learn { $0.setPromisesNotTaken(taken ? 0 : before + 1, in: app) }
        autocomplete.promise.notTaken = taken ? nil : .init(line: promise.line, start: promise.start, before: before)
        if services.autocomplete.learning.promisesStopped(in: app) {
            log.notice("autocomplete: reminders for promises stopped in an app: none of the last \(Autocomplete.Learning.promisesInARow) was taken")
        }
    }

    private func promiseGoesOn(_ found: PromiseReminder.Found) {
        guard let app, let last = autocomplete.promise.notTaken, last.start == found.start, found.line.count > last.line.count,
              found.line.hasPrefix(last.line) else { return }
        services.autocomplete.learn { $0.setPromisesNotTaken(last.before, in: app) }
    }

    func promiseSettled(_ promise: PromiseReminder.Found?) {
        guard let promise else { return }
        autocomplete.promise.settled.insert(promiseMark(promise.sentence))
    }

    private func promiseIsSettled(_ found: PromiseReminder.Found) -> Bool {
        guard !autocomplete.promise.settled.isEmpty else { return false }
        return found.sentence.indices.contains { autocomplete.promise.settled.contains(promiseMark(found.sentence[...$0])) }
    }

    private func promiseMark(_ sentence: some StringProtocol) -> Int {
        var hasher = Hasher()
        hasher.combine(app)
        hasher.combine(String(sentence))
        return hasher.finalize()
    }

    func addToReminders(_ reminder: ReminderDraft, from source: ReminderSource) {
        let kind = reminder.due == nil ? "no date" : reminder.hasTime ? "a time" : "a day"
        log.notice("\(source.name): adding one with \(kind)")
        let progress = tr("正在加到提醒事项…", "Adding to Reminders…")
        say(progress, lasting: Self.progressNoticeLimit)
        tasks.addReminder(reminder, from: source, progress: progress, fieldSession: fieldSession, with: services, errorKind: errorKinds)
    }
}
