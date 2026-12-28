import Foundation

extension ReminderParser {
    private struct Spoken {
        var draft: ReminderDraft
        var isKorean: Bool
        var namesDay: Bool
        var hasOwnDay: Bool
        var hasOwnClock: Bool

        var ownParts: Int { (hasOwnDay ? 2 : 0) + (hasOwnClock ? 1 : 0) }
    }

    private struct Day {
        var phrase: Phrase
        var later: DateComponents?
        var skipsToday = false
        var repeats = false
        var needsClock = false
    }

    public func parse(_ text: String, now: Date) -> ReminderDraft {
        let source = Self.halfWidth(String(text.prefix(Self.readLength)))
        let korean = source.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
        let mayBeJapanese = KanjiText.saysJapanese(source) || !korean && KanjiText.mixesJapaneseForms(source)
        let reading = spoken(text, source, korean: korean, japanese: mayBeJapanese, now: now)
        if korean || mayBeJapanese, !Self.saysDayInAnotherLanguage(source, besidesWhole: false) {
            let words = korean ? SpokenTimes.korean : .japanese, unread = korean ? SpokenTimes.unreadKorean : SpokenTimes.unreadJapanese
            let isOpen =
                reading?.namesDay == true ? startsVaguely(source, words, unread, now: now) : leavesTimeOpen(text, source, unread, now: now)
            if isOpen {
                return ReminderDraft(title: Self.title(text, without: []), writtenAsRepeating: !words.repeats.all(in: source).isEmpty)
            }
        }
        guard let spoken = reading,
            spoken.ownParts > 0
                || (spoken.isKorean ? !source.containsHan : mayBeJapanese && KanjiText.fitsJapanese(source))
                    && !Self.saysLatinWords(source),
            !Self.saysDayInAnotherLanguage(source, besidesWhole: spoken.ownParts == 3)
        else { return written(text, now: now) }
        let isSure = spoken.isKorean || mayBeJapanese
        if spoken.namesDay, isSure { return spoken.draft }
        let written = written(text, now: now)
        guard let due = written.due, let day = calendar.date(from: due) else { return spoken.draft }
        if spoken.namesDay || !isSure { return written.hasTime || !spoken.draft.hasTime ? written : spoken.draft }
        let ahead = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
        return (0...1).contains(ahead) ? spoken.draft : written
    }

    private func spoken(_ text: String, _ source: String, korean: Bool, japanese: Bool, now: Date) -> Spoken? {
        let inKorean = korean ? spoken(text, source, .korean, now: now) : nil
        guard !korean || japanese, japanese || KanjiText.fitsJapanese(source), let inJapanese = spoken(text, source, .japanese, now: now)
        else {
            return inKorean
        }
        guard let inKorean, inKorean.ownParts >= inJapanese.ownParts else { return inJapanese }
        return inKorean
    }

    private static func saysLatinWords(_ source: String) -> Bool {
        source.replacingOccurrences(of: "[ap]\\.?m\\.?(?![a-z])", with: "", options: [.regularExpression, .caseInsensitive])
            .contains { $0.isASCII && $0.isLetter }
    }

    private static func saysDayInAnotherLanguage(_ source: String, besidesWhole isWhole: Bool) -> Bool {
        let english =
            "\\b(?:today|tomorrow|tonight|(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?|(?:next|this) (?:week|month|year|weekend)|in [0-9]+|on the|"
            + "(?:jan|feb|mar|apr|may|june?|july?|aug|sept?|oct|nov|dec)[a-z]*\\.? [0-9]+)\\b"
        let chinese =
            "[明后後今昨][天早晚]|[聽听]日|上午|下午|中午|[早晚]上|凌晨|傍晚|[周週][一二三四五六]|(?<![今来先毎々])[周週][日天](?![曜・])|[明后後]年|[上下本每][周週月]|[上下這这][個个]月|[每毎]天|每日|[礼禮]拜|星期"
            + "|[0-9一二三四五六七八九十]时"
        let count = "[0-9一二三四五六七八九十](?:[號号](?![館室車線棟機店艇])|[點点](?!\\p{Hiragana}|\\p{Katakana}))"
        if source.range(of: chinese, options: .regularExpression) != nil { return true }
        if isWhole { return false }
        return source.range(of: english, options: [.regularExpression, .caseInsensitive]) != nil
            || source.range(of: count, options: .regularExpression) != nil
    }

    private func spoken(_ text: String, _ source: String, _ words: SpokenTimes, now: Date) -> Spoken? {
        var ranges: [Range<String.Index>], reading: Phrase, namesDay = true, repeats = !words.repeats.all(in: source).isEmpty,
            dayRange: Range<String.Index>?,
            clockRange: Range<String.Index>?
        let awhile = afterAWhile(in: source, words, now: now)
        let named = repeats ? awhile.flatMap { repeatingDay(in: source, words, after: $0.0, now: now) } : nil
        if named == nil, let (phrase, taken) = awhile {
            (reading, ranges, dayRange, clockRange) = (phrase, taken, taken.first, taken.last)
        } else {
            var day = named ?? day(in: source, words, every: words.step(of: source), repeats: repeats, now: now)
            let clock =
                clock(in: source, words, besides: day?.phrase.range, now: now)
                ?? day.flatMap { partOfDay(in: source, words, after: $0.phrase.range) }
            if day?.needsClock == true, clock?.time == nil { day = nil }
            guard let joined = joined(day, clock, now: now) else { return nil }
            (reading, namesDay) = (joined, day != nil || clock?.day != nil)
            (dayRange, clockRange) = (day?.phrase.range, clock?.range)
            repeats = repeats || day?.repeats == true
            ranges = [dayRange, clockRange].compactMap { $0 }
        }
        reading.time?.mayBeTonights = true
        guard let found = moment(of: reading, now: now, night: false) else { return nil }
        func isOwn(_ range: Range<String.Index>?) -> Bool { range.map { !words.letters.all(in: String(source[$0])).isEmpty } ?? false }
        let date = repeats ? comingRepeat(of: found.date, hasTime: found.hasTime, every: words.step(of: source), now: now) : found.date
        func place(_ index: String.Index) -> String.Index {
            text.index(text.startIndex, offsetBy: source.distance(from: source.startIndex, to: index))
        }
        let taken = repeats ? [] : ranges.map { place($0.lowerBound)..<place($0.upperBound) }
        let title = Self.title(text, without: taken)
        return Spoken(
            draft: draft(title, date: date, hasTime: found.hasTime, repeating: repeats),
            isKorean: words.hourWord == SpokenTimes.korean.hourWord,
            namesDay: namesDay, hasOwnDay: isOwn(dayRange), hasOwnClock: isOwn(clockRange))
    }

    static func halfWidth(_ text: String) -> String {
        String(
            text.map { character in
                guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
                    (0xFF0F...0xFF1A).contains(scalar.value) || (0xFF21...0xFF5A).contains(scalar.value),
                    let ascii = UnicodeScalar(scalar.value - 0xFEE0)
                else { return character }
                return Character(ascii)
            })
    }

    private func joined(_ day: Day?, _ clock: Phrase?, now: Date) -> Phrase? {
        var clock = clock
        let isLate = clock?.part == Self.lateNight
        if isLate { clock?.part = nil }
        guard let day else {
            if isLate, clock?.day != nil { clock?.time?.hour += 24 }
            return clock
        }
        var both = day.phrase
        guard let clock else {
            if day.skipsToday, let later = day.later, both.day.flatMap(calendar.date).map({ calendar.isDate($0, inSameDayAs: now) }) == true
            {
                both.day = later
            }
            return both
        }
        (both.time, both.part) = (clock.time, clock.part)
        if isLate { both.time?.hour += 24 }
        guard let later = day.later, let written = both.day.flatMap(calendar.date), var time = both.time else { return both }
        if time.ambiguous, time.hour < 6 { time.hour += 12 }
        time.ambiguous = false
        guard calendar.isDate(written, inSameDayAs: now), let moment = moment(time, on: written, now: now, night: false), moment <= now
        else { return both }
        both.day = later
        return both
    }

    private static let lateNight = "夜"

    private func afterAWhile(in source: String, _ words: SpokenTimes, now: Date) -> (Phrase, [Range<String.Index>])? {
        for found in words.durations.all(in: source) {
            var unit = (found["unit"] ?? found["unit2"] ?? found["unit3"]).map { words.units[$0] ?? .month } ?? .day
            var amount =
                (found["n"] ?? found["sino"] ?? found["w"] ?? found["name"]).flatMap { Double($0) ?? words.number($0).map(Double.init) }
                ?? 0
            if found["half"] != nil || found["plus"] != nil { amount += 0.5 }
            if let hours = (found["hours"] ?? found["nativehours"]).flatMap(words.number) {
                guard unit == .minute else { continue }
                amount += Double(60 * hours)
            }
            if let days = (found["days"] ?? found["dayname"]).flatMap(words.number) {
                guard unit == .minute || unit == .hour else { continue }
                amount += Double(24 * days * (unit == .minute ? 60 : 1))
            }
            if amount != amount.rounded(), let hours = [Duration.Unit.day: 24.0, .week: 168.0][unit] {
                (amount, unit) = (amount * hours, .hour)
            }
            guard amount > 0, amount <= 10_000, amount == amount.rounded() || unit == .hour else { continue }
            var phrase = reading(of: Duration(range: found.range, amount: amount, unit: unit), now: now)
            guard phrase.exact == nil, let clock = clock(in: source, words, besides: found.range, now: now) else {
                return (phrase, [found.range])
            }
            (phrase.time, phrase.part) = (clock.time, clock.part)
            if clock.part == Self.lateNight {
                phrase.time?.hour += 24
                phrase.part = nil
            }
            return (phrase, [found.range, clock.range])
        }
        return nil
    }

    private func repeatingDay(in source: String, _ words: SpokenTimes, after awhile: Phrase, now: Date) -> Day? {
        guard let start = awhile.day.flatMap(calendar.date),
            source[..<awhile.range.upperBound].range(of: "(?:부터|から)$", options: .regularExpression) != nil
                || source[awhile.range.upperBound...].range(of: "^\\s*(?:부터|から)", options: .regularExpression) != nil
        else { return nil }
        let all = words.dates.all(in: source)
        return repeatingDay(in: source, all, words, every: words.step(of: source), from: start, now: now).map {
            day($0.found, $0.days, isWritten: $0.startsToday)
        }
    }

    private func day(in source: String, _ words: SpokenTimes, every step: DateComponents, repeats: Bool, now: Date) -> Day? {
        let all = words.dates.all(in: source)
        if repeats || all.contains(where: \.namesARepeat), let named = repeatingDay(in: source, all, words, every: step, now: now) {
            return day(named.found, named.days, isWritten: named.startsToday)
        }
        for (index, found) in all.enumerated() {
            let days = occurrences(of: found, words, every: step, now: now)
            guard let first = days.first, !isMeantByAnother(first, found, Array(all.dropFirst(index + 1)), every: step, now: now) else {
                continue
            }
            return day(found, days)
        }
        return nil
    }

    private func day(_ found: ReminderPattern.Found, _ days: [DateComponents], isWritten: Bool = false) -> Day {
        let namesWeekday = ["weekday", "list", "nth"].contains { found[$0] != nil }
        return Day(
            phrase: Phrase(range: found.range, day: days.first), later: days.dropFirst().first, skipsToday: namesWeekday && !isWritten,
            repeats: found.namesARepeat, needsClock: isLikeAFraction(found))
    }

    private func isLikeAFraction(_ found: ReminderPattern.Found) -> Bool {
        guard let month = found["slashmonth"].flatMap(Int.init), let day = found["slashday"].flatMap(Int.init) else { return false }
        return found["slashname"] == nil || month < day && day <= 12
    }

    private func partOfDay(in source: String, _ words: SpokenTimes, after day: Range<String.Index>) -> Phrase? {
        let rest = String(source[day.upperBound...])
        guard let found = words.attached.all(in: rest).first, let part = found["alone"].flatMap(words.part),
            let hour = SpokenTimes.hours[part]
        else { return nil }
        let length = rest.distance(from: rest.startIndex, to: found.range.upperBound)
        return Phrase(range: day.upperBound..<source.index(day.upperBound, offsetBy: length), time: Time(hour: hour, minute: 0), part: part)
    }

    private func clock(in source: String, _ words: SpokenTimes, besides taken: Range<String.Index>?, now: Date) -> Phrase? {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let free = words.clocks.all(in: source).filter { found in taken.map { !$0.overlaps(found.range) } ?? true }
        let next = free.filter { found in
            taken.map { $0.upperBound <= found.range.lowerBound && Self.onlyJoins(source[$0.upperBound..<found.range.lowerBound]) } ?? false
        }
        for found in next + free {
            if let alone = found["alone"], let part = words.part(alone), let hour = SpokenTimes.hours[part] {
                let isOver = Self.end(of: part).map { $0 <= calendar.component(.hour, from: now) } ?? false
                return Phrase(range: found.range, day: today, time: isOver ? nil : Time(hour: hour, minute: 0), part: isOver ? nil : part)
            }
            if let time = time(of: found, words).map({ start(at: $0, written: found, words) }) {
                let isLate = ["晚上", "半夜"].contains(found["part"].flatMap(words.part)) && time.hour < 5
                let isToday = found["part"].map { SpokenTimes.todaysParts.contains($0.filter { !$0.isWhitespace }) } ?? false
                return Phrase(
                    range: rangeTaken(by: found, in: source, words), day: isToday ? today : nil, time: time,
                    part: isLate ? Self.lateNight : nil)
            }
        }
        return nil
    }

    private func time(of found: ReminderPattern.Found, _ words: SpokenTimes) -> Time? {
        if let noon = found["noon"] { return Time(hour: noon == "자정" ? 24 : 12, minute: 0) }
        guard let hour = Self.digits(of: found).flatMap(words.number), hour <= 29 else { return nil }
        let written = found["half"] != nil ? 30 : (found["minute"] ?? found["m"]).flatMap(words.number) ?? 0
        guard written < 60 else { return nil }
        let (minute, earlier) = found["before"] == nil ? (written, 0) : (0, written)
        guard let part = Self.halfOfDay(of: found).flatMap(words.part) else {
            return Time(
                hour: hour, minute: minute, ambiguous: (1...12).contains(hour) && !Self.has24Hours(found), minutesEarlier: earlier)
        }
        return Self.hour(hour, said: part).map { Time(hour: $0, minute: minute, minutesEarlier: earlier) }
    }

    private func rangeTaken(by found: ReminderPattern.Found, in source: String, _ words: SpokenTimes) -> Range<String.Index> {
        guard found["part"] != nil || Self.digits(of: found).flatMap(words.number).map({ $0 > 12 }) == true,
            let extra = ["afterhour", "after"].compactMap({ found.places[$0] }).first, extra.upperBound == found.range.upperBound
        else { return found.range }
        let kept = source[found.range.lowerBound..<extra.lowerBound].lastIndex { !$0.isWhitespace } ?? found.range.lowerBound
        return found.range.lowerBound..<source.index(after: kept)
    }

    private static func digits(of found: ReminderPattern.Found) -> String? {
        found["hour"] ?? found["native"] ?? found["h"] ?? found["h12"] ?? found["bare"]
    }

    private static func halfOfDay(of found: ReminderPattern.Found) -> String? {
        found["part"] ?? found["afterhour"] ?? found["after"] ?? found["after12"]
    }

    private static func has24Hours(_ found: ReminderPattern.Found) -> Bool {
        let digits = digits(of: found) ?? ""
        return digits.count > 1 && "0〇零".contains(digits.prefix(1))
    }

    private func start(at time: Time, written found: ReminderPattern.Found, _ words: SpokenTimes) -> Time {
        guard Self.halfOfDay(of: found) == nil, (1...12).contains(time.hour), let tail = found["tail"],
            let last = words.clocks.all(in: tail).first ?? words.clocks.all(in: tail + words.hourWord).first,
            let end = self.time(of: last, words), !end.ambiguous,
            time.ambiguous || Self.halfOfDay(of: last) != nil
        else { return time }
        let readings = [time.hour % 12, time.hour % 12 + 12].map { 60 * $0 + time.minute }, until = 60 * end.hour + end.minute
        guard let minutes = readings.last(where: { $0 < until }) ?? readings.last(where: { $0 < until + 24 * 60 }) else { return time }
        return Time(hour: minutes / 60, minute: minutes % 60, minutesEarlier: time.minutesEarlier)
    }

    private static func hour(_ hour: Int, said part: String) -> Int? {
        switch part {
        case "午前": return hour <= 12 ? hour % 12 : hour
        case "下午": return hour <= 12 ? hour % 12 + 12 : hour
        case "晚上" where (1...4).contains(hour): return hour
        case "中午" where (1...5).contains(hour): return hour + 12
        case "凌晨" where (9...11).contains(hour), "半夜" where (9...11).contains(hour): return hour + 12
        default: return Self.hour(hour, in: part)
        }
    }
}
