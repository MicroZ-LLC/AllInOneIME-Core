import Foundation

extension ReminderParser {
    public func parse(_ text: String, now: Date) -> ReminderDraft {
        let source = Self.halfWidth(String(text.prefix(Self.readLength)))
        if let words = [SpokenTimes.korean, .japanese].first(where: { $0.says(source) }),
            let draft = spoken(text, source, words, now: now)
        {
            return draft
        }
        let draft = written(text, now: now)
        guard draft.due == nil, KanjiText.fitsJapanese(source) else { return draft }
        return spoken(text, source, .japanese, now: now) ?? draft
    }

    private func spoken(_ text: String, _ source: String, _ words: SpokenTimes, now: Date) -> ReminderDraft? {
        var ranges: [Range<String.Index>] = [], reading: Phrase?
        if let exact = exact(in: source, words, now: now) {
            (reading, ranges) = (exact, [exact.range])
        } else {
            let day = day(in: source, words, now: now)
            let clock = clock(in: source, words, besides: day?.range)
            reading = joined(day, clock, now: now)
            ranges = [day?.range, clock?.range].compactMap { $0 }
        }
        guard let reading, let found = moment(of: reading, now: now, night: false) else { return nil }
        guard words.repeats.all(in: source).isEmpty else {
            return draft(Self.title(text, without: []), date: found.date, hasTime: found.hasTime, repeating: true)
        }
        func place(_ index: String.Index) -> String.Index {
            text.index(text.startIndex, offsetBy: source.distance(from: source.startIndex, to: index))
        }
        let taken = ranges.map { place($0.lowerBound)..<place($0.upperBound) }
        return draft(Self.title(text, without: taken), date: found.date, hasTime: found.hasTime)
    }

    static func halfWidth(_ text: String) -> String {
        String(
            text.map { character in
                guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
                    (0xFF10...0xFF1A).contains(scalar.value),
                    let ascii = UnicodeScalar(scalar.value - 0xFEE0)
                else { return character }
                return Character(ascii)
            })
    }

    private func joined(_ day: Phrase?, _ clock: Phrase?, now: Date) -> Phrase? {
        guard var both = day else { return clock }
        if let clock { (both.time, both.part) = (clock.time, clock.part) }
        return both
    }

    private func exact(in source: String, _ words: SpokenTimes, now: Date) -> Phrase? {
        for found in words.durations.all(in: source) {
            let unit = (found["unit"] ?? found["unit2"] ?? found["unit3"]).map { words.units[$0] ?? .month } ?? .day
            var amount = (found["n"] ?? found["w"] ?? found["name"]).flatMap(words.number).map(Double.init) ?? 0
            if found["half"] != nil || found["plus"] != nil { amount += 0.5 }
            let whole = amount == amount.rounded() || unit == .hour
            guard amount > 0, whole else { continue }
            var phrase = reading(of: Duration(range: found.range, amount: amount, unit: unit), now: now)
            guard phrase.exact == nil, let clock = clock(in: source, words, besides: found.range),
                clock.range.lowerBound >= found.range.upperBound,
                source[found.range.upperBound..<clock.range.lowerBound].allSatisfy(\.isWhitespace)
            else { return phrase }
            (phrase.time, phrase.range) = (clock.time, found.range.lowerBound..<clock.range.upperBound)
            return phrase
        }
        return nil
    }

    private func day(in source: String, _ words: SpokenTimes, now: Date) -> Phrase? {
        for found in words.dates.all(in: source) {
            if let day = date(of: found, words, now: now) { return Phrase(range: found.range, day: day) }
        }
        return nil
    }

    private func date(of found: ReminderPattern.Found, _ words: SpokenTimes, now: Date) -> DateComponents? {
        let today = calendar.startOfDay(for: now)
        func after(_ days: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: days, to: today).map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        if let month = found["month"].flatMap(words.number), let day = found["day"].flatMap(words.number) {
            let year = found["year"].flatMap(words.number) ?? found["era"].flatMap(words.number).map { $0 + 2018 }
            return valid(DateComponents(year: year ?? calendar.component(.year, from: now), month: month, day: day))
                .map { year == nil ? notPast($0, now: now) : $0 }
        }
        if let day = found["mday"].flatMap(words.number) {
            let next = ["来", "다음"].contains(found["which"]) ? 1 : 0
            guard let month = calendar.date(byAdding: .month, value: next, to: today) else { return nil }
            return valid(
                DateComponents(year: calendar.component(.year, from: month), month: calendar.component(.month, from: month), day: day))
        }
        if let name = found["name"] { return words.days[name.filter { !$0.isWhitespace }].flatMap(after) }
        let index = Self.mondayFirst(calendar.component(.weekday, from: today))
        if let weekday = found["weekday"]?.first.flatMap({ words.weekdays.firstIndex(of: $0) }) {
            if let weeks = found["week"].flatMap({ words.weeks[$0] }) { return after(7 * weeks + weekday - index) }
            let ahead = (weekday - index + 7) % 7
            return after(ahead == 0 && found["next"] != nil ? 7 : ahead)
        }
        if let only = found["only"].flatMap(words.number) { return dayOfMonth(only, now: now) }
        let weeks = found["endweek"].flatMap { words.weeks[$0] } ?? 0
        return after(weeks == 0 && index >= 5 ? 0 : 7 * weeks + 5 - index)
    }

    private func valid(_ day: DateComponents) -> DateComponents? {
        guard let date = calendar.date(from: day), calendar.component(.day, from: date) == day.day,
            calendar.component(.month, from: date) == day.month
        else { return nil }
        return calendar.dateComponents([.year, .month, .day], from: date)
    }

    private func clock(in source: String, _ words: SpokenTimes, besides taken: Range<String.Index>?) -> Phrase? {
        for found in words.clocks.all(in: source) where taken.map({ !$0.overlaps(found.range) }) ?? true {
            if let alone = found["alone"], let part = words.parts[alone.filter { !$0.isWhitespace }] {
                return Phrase(range: found.range, time: Time(hour: part == "早上" ? 9 : 19, minute: 0), part: part)
            }
            guard let time = time(of: found, words) else { continue }
            return Phrase(range: found.range, time: time)
        }
        return nil
    }

    private func time(of found: ReminderPattern.Found, _ words: SpokenTimes) -> Time? {
        if let noon = found["noon"] { return Time(hour: noon == "자정" ? 24 : 12, minute: 0) }
        guard let hour = (found["hour"] ?? found["native"] ?? found["h"]).flatMap(words.number), hour <= 29 else { return nil }
        let minute = found["half"] != nil ? 30 : (found["minute"] ?? found["m"]).flatMap(words.number) ?? 0
        guard minute < 60 else { return nil }
        guard let written = found["part"]?.filter({ !$0.isWhitespace }),
            let part = words.parts[written] ?? words.parts[written.uppercased()]
        else { return Time(hour: hour, minute: minute, ambiguous: found["h"] == nil && (1...12).contains(hour)) }
        if part == "午前" { return Time(hour: hour % 12 + (hour > 12 ? 12 : 0), minute: minute) }
        if part == "下午", hour == 12 { return Time(hour: 12, minute: minute) }
        if part == "凌晨", (9...11).contains(hour) { return Time(hour: hour + 12, minute: minute) }
        return Self.hour(hour, in: part).map { Time(hour: $0, minute: minute) }
    }
}
