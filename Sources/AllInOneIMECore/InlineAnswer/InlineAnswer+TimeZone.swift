import Foundation

extension InlineAnswer {
    static let timeZone = Finder(kind: .timeZone) { line, setting in
        [timeThenZone(line), zoneThenTime(line)].compactMap { $0 }.map { typed in
            Match(length: typed.length) { wording in
                typed.zone.isAmbiguousInChinese && wording.isChinese ? nil : converted(typed, setting, wording)
            }
        }
    }

    struct ClockTime {
        var hour: Int
        var minute: Int
        var typedHour: Int?

        var saysHalfDay: Bool { typedHour != nil }
    }

    private struct TypedTime {
        var time: ClockTime
        var zone: NamedZone
        var length: Int
    }

    private static func timeThenZone(_ typed: InlineAnswerLine) -> TypedTime? {
        for exactly in [true, false] {
            var line = typed
            let names = zones.flatMap(\.names).map { exactly ? $0 : $0.lowercased() }
            guard let name = line.take(longestOf: names, exactly: exactly),
                let zone = zones.first(where: { $0.names.contains { $0 == name || !exactly && $0.lowercased() == name } })
            else { continue }
            line.skipSpaces()
            let halfDay = line.last.map { $0.isLetter || $0 == "." } ?? false
            guard exactly || halfDay && name.count > 2, let time = line.takeTime() else { continue }
            return TypedTime(time: time, zone: zone, length: line.length)
        }
        return nil
    }

    private static func zoneThenTime(_ typed: InlineAnswerLine) -> TypedTime? {
        var line = typed
        guard let time = line.takeTime(afterZone: true) else { return nil }
        line.skipSpaces()
        let named = zones.filter(\.isChineseName)
        guard let name = line.take(longestOf: named.flatMap(\.names)), let zone = named.first(where: { $0.names.contains(name) })
        else { return nil }
        return TypedTime(time: time, zone: zone, length: line.length)
    }

    private static func converted(_ typed: TypedTime, _ setting: Setting, _ wording: Wording) -> Written? {
        guard let source = typed.zone.zone else { return nil }
        let there = setting.calendar(in: source)
        var parts = there.dateComponents([.year, .month, .day], from: setting.now)
        (parts.hour, parts.minute) = (typed.time.hour, typed.time.minute)
        guard let moment = there.date(from: parts), let target = target(for: moment, from: source, setting) else { return nil }
        let here = setting.calendar(in: target)
        let read = here.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        guard let hour = read.hour, let minute = read.minute, let day = dayNumber(read), let sourceDay = dayNumber(parts) else {
            return nil
        }
        let place = cityName(target, wording), minutes = (minute < 10 ? "0" : "") + String(minute)
        let other = day == sourceDay ? nil : (day > sourceDay ? nextDay : previousDay)[wording]
        guard wording == .english else { return wording.written("\(place)\(other ?? "") \(hour):\(minutes)") }
        let clock = "\((hour + 11) % 12 + 1):\(minutes) \(hour < 12 ? "AM" : "PM")"
        return wording.written([clock, other, "in \(place)"].compactMap { $0 }.joined(separator: " "))
    }

    private static let nextDay = Words("next day", "次日")
    private static let previousDay = Words("previous day", "前一天")

    private static func dayNumber(_ parts: DateComponents) -> Int? {
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return (year * 12 + month) * 31 + day
    }

    private static func target(for moment: Date, from source: TimeZone, _ setting: Setting) -> TimeZone? {
        let offset = source.secondsFromGMT(for: moment)
        if setting.timeZone.secondsFromGMT(for: moment) != offset { return setting.timeZone }
        guard setting.writesChinese, let beijing = TimeZone(identifier: beijing), beijing.secondsFromGMT(for: moment) != offset
        else { return nil }
        return beijing
    }
}

extension InlineAnswerLine {
    private enum HalfDay {
        case morning
        case noon
        case afternoon
        case evening

        func hour(_ hour: Int) -> Int? {
            switch self {
            case .morning: return hour < 12 ? hour : nil
            case .noon: return hour == 12 || hour == 11 ? hour : (1...2).contains(hour) ? hour + 12 : nil
            case .afternoon: return hour < 12 ? (hour > 0 ? hour + 12 : nil) : hour
            case .evening: return hour > 12 ? hour : (5...11).contains(hour) ? hour + 12 : nil
            }
        }
    }

    private static let englishHalfDays = ["am": 0, "a.m.": 0, "pm": 12, "p.m.": 12]
    private static let chineseHalfDays: [String: HalfDay] = [
        "凌晨": .morning, "早上": .morning, "早晨": .morning, "上午": .morning, "中午": .noon, "下午": .afternoon, "傍晚": .afternoon,
        "晚上": .evening,
    ]

    mutating func takeTime(afterZone: Bool = false) -> InlineAnswer.ClockTime? {
        if let halfDay = take(longestOf: Self.englishHalfDays.keys).flatMap({ Self.englishHalfDays[$0] }) {
            skipSpaces()
            guard let time = takeColonTime(hourAlone: true), (1...12).contains(time.hour), afterZone || startsClock else { return nil }
            return .init(hour: time.hour % 12 + halfDay, minute: time.minute, typedHour: time.hour)
        }
        guard let time = takeChineseHour() ?? takeColonTime(hourAlone: false) else { return nil }
        let clock = self
        skipSpaces()
        guard let named = take(longestOf: Self.chineseHalfDays.keys), let halfDay = Self.chineseHalfDays[named] else {
            self = clock
            return afterZone || startsClock ? time : nil
        }
        return halfDay.hour(time.hour).map { .init(hour: $0, minute: time.minute, typedHour: time.hour) }
    }

    private var startsClock: Bool { startsWord && last != ":" && last != "." && last != "/" && last != "第" }

    private mutating func takeColonTime(hourAlone: Bool) -> InlineAnswer.ClockTime? {
        let start = self
        if let minute = takeDigits(2...2), minute < 60, take(":") || take("："), let hour = takeDigits(1...2), hour < 24 {
            return .init(hour: hour, minute: minute)
        }
        self = start
        guard hourAlone, let hour = takeDigits(1...2), hour < 24 else { return nil }
        return .init(hour: hour, minute: 0)
    }

    private mutating func takeChineseHour() -> InlineAnswer.ClockTime? {
        let start = self
        var minute = 0
        if take("半") {
            minute = 30
        } else if take("分") || last?.isNumber == true, last != "点", last != "點" {
            guard let typed = takeDigits(1...2) ?? takeChineseCount(), typed < 60 else { return restore(start) }
            minute = typed
        }
        guard take("点") || take("點"), let hour = takeDigits(1...2) ?? takeChineseCount(), hour < 24 else { return restore(start) }
        return .init(hour: hour, minute: minute)
    }

    private mutating func restore(_ start: InlineAnswerLine) -> InlineAnswer.ClockTime? {
        self = start
        return nil
    }

    private mutating func takeChineseCount() -> Int? {
        let numerals = Set("零〇一二两兩三四五六七八九十")
        let written = String(characters[..<end].reversed().prefix(while: numerals.contains).reversed())
        guard (1...3).contains(written.count), let value = RewriteNumbers.chineseValue(written), let count = Int(exactly: value) else {
            return nil
        }
        for _ in written { _ = last.map { take($0) } }
        return count
    }
}
