import Foundation

enum RewriteAddresses {
    private static let email = rewritePattern("[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+")
    private static let url = rewritePattern("(?:https?://|www\\.)[A-Za-z0-9\\-._~:/?#\\[\\]@!$&*+=%]+", ignoringCase: true)
    private static let domain = rewritePattern("(?<![A-Za-z0-9@._-])(?:[A-Za-z0-9-]+\\.)+(?:com|org|net|io|cn|dev)"
        + "(?![A-Za-z0-9])(?:/[A-Za-z0-9\\-._~/?#=&%]*)?", ignoringCase: true)
    private static let phone = rewritePattern("(?<![0-9A-Za-z.,$¥])(?:\\+[0-9]{1,3}[- ]?)?(?:1[3-9][0-9][- ]?[0-9]{4}[- ]?[0-9]{4}"
        + "|[0-9]{3}[- ][0-9]{3,4}[- ][0-9]{4}|[0-9]{3}-[0-9]{4}|0[0-9]{2,3}-[0-9]{7,8}|400[- ]?[0-9]{3}[- ]?[0-9]{4})(?![0-9])")

    static func values(in text: RewriteText) -> [RewriteValue] {
        let found = [email, url, domain].compactMap { $0 }.flatMap { text.matches($0) }.map { match in
            var range = match.range
            while range.count > 1, ".,:!?".contains(text.masked[range.upperBound - 1]) { range = range.dropLast() }
            var key = String(text.masked[range]).lowercased()
            for prefix in ["https://", "http://", "www."] where key.hasPrefix(prefix) { key.removeFirst(prefix.count) }
            while key.hasSuffix("/") { key.removeLast() }
            return value(key, range, text)
        }
        let phones = (phone.map { text.matches($0) } ?? []).map { match in
            value(match.groups[0]?.filter(\.isNumber) ?? "", match.range, text)
        }
        return found + phones
    }

    private static func value(_ key: String, _ range: Range<Int>, _ text: RewriteText) -> RewriteValue {
        RewriteValue(kind: .address, meaning: .address(key), written: text.written(range), range: range)
    }
}

enum RewriteTimes {
    private static let namedHours = rewritePattern("\\b(noon|midday|midnight)\\b", ignoringCase: true)

    static func values(in text: RewriteText) -> [RewriteValue] {
        let joined = String(text.masked)
        let places = text.offsets(in: joined)
        let clocks = ReminderParser.clocks(in: joined).compactMap { clock -> RewriteValue? in
            var range = places.characters(NSRange(clock.range, in: joined))
            if String(text.masked[range]).lowercased().hasPrefix("at ") { range = range.dropFirst(3) }
            var hour = clock.hour
            var half: Bool?
            if let meridiem = clock.meridiem {
                hour = hour % 12 + (meridiem == "p" ? 12 : 0)
                half = meridiem == "p"
            } else if let part = ReminderParser.partOfDay(before: clock.range.lowerBound, in: joined) {
                hour = ReminderParser.hour(hour, in: part.word) ?? hour
                half = hour % 24 >= 12
                range = places.character(at: part.start.utf16Offset(in: joined))..<range.upperBound
            } else if hour == 0 || hour > 12 {
                half = hour >= 12
            }
            return value(hour, clock.minute, half, range, text)
        }
        let named = (namedHours.map { text.matches($0) } ?? []).map { match in
            let midnight = match.groups[0]?.lowercased() == "midnight"
            return value(midnight ? 0 : 12, 0, !midnight, match.range, text)
        }
        return clocks + named
    }

    private static func value(_ hour: Int, _ minute: Int, _ half: Bool?, _ range: Range<Int>, _ text: RewriteText) -> RewriteValue {
        RewriteValue(kind: .time, meaning: .time(hour: hour % 24, minute: minute, half: half), written: text.written(range), range: range)
    }
}
