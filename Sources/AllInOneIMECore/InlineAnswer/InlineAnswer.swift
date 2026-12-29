import Foundation

public enum InlineAnswer {
    public enum Kind: String, CaseIterable, Sendable {
        case sum, date, timeZone, unit, timestamp, currency, mail, link, portion, duration, countdown, capitals
    }

    public struct Place: Sendable {
        public var timeZone: TimeZone
        public var region: String

        public init(timeZone: TimeZone, region: String) {
            self.timeZone = timeZone
            self.region = region
        }

        public static var current: Place {
            Place(timeZone: .autoupdatingCurrent, region: Locale.autoupdatingCurrent.region?.identifier ?? "")
        }
    }

    public struct Setting: Sendable {
        var now: Date
        var timeZone: TimeZone
        var region: String
        var interfaceLanguage: String
        var writesChinese: Bool
        var rates: CurrencyRates?
        var mail: String?
        var link: String?

        public init(now: Date, timeZone: TimeZone, region: String, interfaceLanguage: String, writesChinese: Bool) {
            self.now = now
            self.timeZone = timeZone
            self.region = region
            self.interfaceLanguage = interfaceLanguage
            self.writesChinese = writesChinese
        }

        func calendar(in zone: TimeZone? = nil) -> Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone ?? timeZone
            return calendar
        }
    }

    public struct Answer: Equatable, Sendable {
        public let kind: Kind
        public let text: String
        public let alone: String?
        public let replaces: Bool
    }

    struct Written {
        var added: String
        var alone: String?
    }

    struct Match {
        var length: Int
        var mayBeUnfinished = false
        var replaces = false
        var written: (Wording) -> Written?
    }

    struct Found {
        var answer: Answer
        var length: Int
        var mayBeUnfinished: Bool
    }

    struct Finder: Sendable {
        var kind: Kind
        var matches: @Sendable (InlineAnswerLine, Setting) -> [Match]
    }

    static let finders = finders(inAnyLanguage: true) + finders(inAnyLanguage: false)

    private static func finders(inAnyLanguage: Bool) -> [Finder] {
        inAnyLanguage
            ? [sum, timestamp]
            : [date, timeZone, unit, currency, mail, link, portion, duration, countdown, capitals]
    }

    static func finders(for line: String) -> [Finder] {
        TextLanguage.hasOwnRules(line) ? finders : finders(inAnyLanguage: true)
    }

    static let scanned = 200

    public static func answer(before: String, after: String, in setting: Setting) -> Answer? {
        found(before: before, after: after, in: setting)?.answer
    }

    static func found(before: String, after: String, in setting: Setting) -> Found? {
        guard Autocomplete.isBlankToTheLineEnd(after) else { return nil }
        let whole = Autocomplete.caretLine(before)
        guard let last = whole.last, !last.isWhitespace else { return nil }
        let line = InlineAnswerLine(whole.suffix(scanned), startsLine: whole.count <= scanned)
        var longest: Found?
        for finder in finders(for: whole) {
            for match in finder.matches(line, setting) where match.length > longest?.length ?? 0 {
                let wording = Wording(line: whole, answering: match.length, interfaceLanguage: setting.interfaceLanguage)
                guard let written = match.written(wording) else { continue }
                longest = Found(
                    answer: Answer(kind: finder.kind, text: written.added, alone: written.alone, replaces: match.replaces),
                    length: match.length,
                    mayBeUnfinished: match.mayBeUnfinished)
            }
        }
        return longest
    }
}
