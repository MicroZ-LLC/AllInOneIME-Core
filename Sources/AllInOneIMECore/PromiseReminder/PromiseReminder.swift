import Foundation

public enum PromiseReminder {
    public struct Offer: Equatable, Sendable {
        public let title: String
        public let draft: ReminderDraft
    }

    struct Found: Equatable {
        var offer: Offer
        var line: String
        var start: Int
        var sentence: String
        var isClosed: Bool
    }

    static let longestTitle = 40
    static let scanned = 200

    public static func offer(before: String, after: String, now: Date, calendar: Calendar, parse: (String) -> ReminderDraft) -> Offer? {
        found(before: before, after: after, now: now, calendar: calendar, parse: parse)?.offer
    }

    static func found(before: String, after: String, now: Date, calendar: Calendar, parse: (String) -> ReminderDraft) -> Found? {
        guard Autocomplete.isBlankToTheLineEnd(after) else { return nil }
        let line = Autocomplete.caretLine(before)
        guard TextLanguage.hasOwnRules(line), let sentence = PromiseSentence(endOf: line, scanning: scanned) else { return nil }
        for index in sentence.clauses.indices.reversed() {
            for language in PromiseLanguage.all where language.allows(sentence, promiseAt: index) {
                guard let promise = promise(at: index, of: sentence, in: language, parse: parse),
                    isAhead(promise, in: language, now: now, calendar: calendar)
                else { continue }
                var draft = promise.draft
                draft.title = shortened(promise.title)
                return Found(
                    offer: Offer(title: draft.title, draft: draft), line: line, start: sentence.offsets[index],
                    sentence: sentence.text(from: index), isClosed: sentence.isClosed)
            }
        }
        return nil
    }

    static func mayBePart(of typed: String) -> Bool {
        let line = Autocomplete.caretLine(typed)
        return PromiseLanguage.all.contains { $0.contains($0.subjects, in: line) || $0.contains($0.deeds, in: line) }
    }

    static func closes(_ typed: String) -> Bool { typed.last.map(PromiseSentence.closers.contains) ?? false }

    static func label(_ offer: Offer) -> String {
        let when = UIText.when(offer.draft)
        return tr("加提醒：\(when) \(offer.title)", "Remind me: \(when) · \(offer.title)")
    }

    static func added(_ reminder: ReminderDraft) -> String {
        let when = UIText.when(reminder)
        return tr("已加提醒：\(when)（在「提醒事项」里）", "Reminder added: \(when) (in Reminders)")
    }

    private struct Promise {
        var title: String
        var draft: ReminderDraft
        var clause: String
    }

    private static func promise(
        at index: Int, of sentence: PromiseSentence, in language: PromiseLanguage,
        parse: (String) -> ReminderDraft
    ) -> Promise? {
        let clause = language.withoutLeadIns(sentence.clauses[index])
        let following = sentence.clauses[(index + 1)...].prefix(2)
        guard language.contains(language.subjects, in: clause),
            language.contains(language.deeds, in: ([clause] + following).joined(separator: " "))
        else { return nil }
        if index > 0, let whole = timeOnly(sentence.clauses[index - 1], in: language, parse: parse).map({ $0 + language.comma + clause }),
            let promise = timed(whole, in: language, parse: parse)
        {
            return promise
        }
        if let promise = timed(clause, in: language, parse: parse) { return promise }
        guard let next = following.first else { return nil }
        if let title = language.deed(in: clause), timeOnly(next, in: language, parse: parse) != nil {
            return Promise(title: title, draft: parse(next), clause: clause)
        }
        guard language.saysOnlyWho(parse(clause).title) else { return nil }
        let whole = timeOnly(next, in: language, parse: parse) == nil ? [clause, next] : [clause] + following
        return timed(whole.joined(separator: language.comma), in: language, parse: parse)
    }

    private static func timed(_ clause: String, in language: PromiseLanguage, parse: (String) -> ReminderDraft) -> Promise? {
        let draft = parse(clause)
        guard draft.due != nil, let title = language.deed(in: draft.title),
            language.timeStandsAlone(in: clause, leaving: draft.title, title: title)
        else { return nil }
        return Promise(title: title, draft: draft, clause: clause)
    }

    private static func timeOnly(_ clause: String, in language: PromiseLanguage, parse: (String) -> ReminderDraft) -> String? {
        let clause = language.withoutLeadIns(clause), draft = parse(clause)
        return draft.due != nil && !draft.title.contains(where: \.isLetter) ? clause : nil
    }

    private static func isAhead(_ promise: Promise, in language: PromiseLanguage, now: Date, calendar: Calendar) -> Bool {
        let draft = promise.draft
        guard !draft.writtenAsRepeating, let due = draft.due, !draft.isPast(now: now, calendar: calendar) else { return false }
        guard !draft.hasTime, let day = calendar.date(from: due), calendar.isDate(day, inSameDayAs: now) else { return true }
        return language.commitsToday(promise.clause)
    }

    private static func shortened(_ title: String) -> String {
        guard title.count > longestTitle else { return title }
        return title.prefix(longestTitle - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}
