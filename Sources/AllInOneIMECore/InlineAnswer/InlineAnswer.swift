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
    }

    struct Match {
        var length: Int
        var mayBeUnfinished = false
        var text: (Wording) -> String?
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

    private static let filledIn: Set<Kind> = [.mail, .link]

    private static func lineToAnswer(_ before: String) -> (line: String, spaced: Bool)? {
        var line = Autocomplete.caretLine(before)
        let spaced = line.last.map { " \u{A0}\u{3000}".contains($0) } == true
        if spaced { line.removeLast() }
        guard line.last?.isWhitespace == false else { return nil }
        return (line, spaced)
    }

    private static func text(of match: Match, in whole: String, spaced: Bool, _ setting: Setting) -> String? {
        let wording = Wording(line: whole, answering: match.length, interfaceLanguage: setting.interfaceLanguage)
        guard let text = match.text(wording) else { return nil }
        guard spaced else { return text }
        return text.hasPrefix("：") ? nil : String(text.drop(while: \.isWhitespace))
    }

    static func asks(for finder: Finder, before: String, in setting: Setting) -> Bool {
        guard let (whole, spaced) = lineToAnswer(before), TextLanguage.hasOwnRules(whole), !spaced || filledIn.contains(finder.kind) else {
            return false
        }
        var probe = setting
        (probe.mail, probe.link) = ("?", "?")
        return finder.matches(InlineAnswerLine(whole.suffix(scanned), startsLine: whole.count <= scanned), probe)
            .contains { text(of: $0, in: whole, spaced: spaced, probe) != nil }
    }

    static func found(before: String, after: String, in setting: Setting) -> Found? {
        guard Autocomplete.isBlankToTheLineEnd(after) else { return nil }
        guard let (whole, spaced) = lineToAnswer(before) else { return nil }
        let line = InlineAnswerLine(whole.suffix(scanned), startsLine: whole.count <= scanned)
        var longest: Found?
        for finder in finders(for: whole) where !spaced || filledIn.contains(finder.kind) {
            for match in finder.matches(line, setting) where match.length > longest?.length ?? 0 {
                guard let text = text(of: match, in: whole, spaced: spaced, setting) else { continue }
                longest = Found(
                    answer: Answer(kind: finder.kind, text: text), length: match.length,
                    mayBeUnfinished: match.mayBeUnfinished)
            }
        }
        return longest
    }
}
