import Foundation

extension Redaction {
    private static let gap = #"(?:[ \-]|[ \t]*\r?\n[ \t]*)"#

    static let card = try! NSRegularExpression(
        pattern: #"(?<![0-9])(?<![0-9][\-.])[0-9](?:"# + gap + #"?[0-9]){12,18}(?![0-9]|[\-.][0-9])"#)
    static let internationalPhone = try! NSRegularExpression(pattern:
        #"(?<![A-Za-z0-9_+])\+[0-9]{1,3}(?:"# + gap + #"?\(?[0-9]{1,4}\)?){2,7}(?![0-9])"#)
    static let phones: [NSRegularExpression] = [
        #"(?:\([0-9]{3}\) ?|[0-9]{3}(?:[.]|"# + gap + #"))[0-9]{3}(?:[.]|"# + gap + #")[0-9]{4}"#,
        #"1[3-9][0-9](?:"# + gap + #"?[0-9]{4}){2}"#,
        #"0[0-9]{1,4}"# + gap + #"[0-9]{3,4}"# + gap + #"?[0-9]{3,4}"#,
    ].map { try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.#/+\-])"# + $0 + #"(?![0-9]|[.\-][0-9])"#) }

    static func cardRanges(in text: String) -> [NSRange] {
        let units = Array(text.utf16)
        let cards = overlappingMatches(of: card, in: text).flatMap { cardNumbers(from: $0.range, in: units) }
        let usual = cards.filter(\.hasUsualGroups), oneLine = usual.filter { $0.breaks == 0 }
        let known = oneLine + usual.filter { $0.breaks > 0 && !$0.overlaps(oneLine) }
        return (known + cards.filter { !$0.hasUsualGroups && !$0.overlaps(known) }).map(\.range)
    }

    static func phoneRanges(in text: String) -> [NSRange] {
        let units = Array(text.utf16)
        let international = overlappingMatches(of: internationalPhone, in: text).compactMap { match in
            let phones = numbers(from: match.range, in: units).filter { (8...15).contains($0.digits.count) && $0.breaks <= 1 }
            guard let oneLine = phones.last(where: { $0.breaks == 0 })?.range else { return phones.last?.range }
            return isBeforeADateOrClock(NSMaxRange(oneLine), in: text) ? oneLine : phones.last?.range
        }
        let local = phones.flatMap { overlappingMatches(of: $0, in: text) }.map(\.range).filter { range in
            numbers(from: range, in: units).last.map { (9...15).contains($0.digits.count) && $0.breaks <= 1 } ?? false
        }
        return international + local
    }

    private static func isBeforeADateOrClock(_ end: Int, in text: String) -> Bool {
        text[String.Index(utf16Offset: end, in: text)...]
            .prefixMatch(of: /[ \t]*\R[ \t]*(?:[0-9]{1,4}[ \t]*[:\/：年月日号點点時时]|[0-9]{4}-[0-9]{1,2}-[0-9])/) != nil
    }

    private struct Number {
        var range: NSRange
        var digits: [Int] = []
        var groups: [Int] = []
        var breaks = 0

        var hasUsualGroups: Bool {
            groups.count == 1 || [[4, 4, 4, 4], [4, 4, 4, 4, 3], [4, 6, 5], [4, 6, 4], [6, 13]].contains(groups)
        }
        func overlaps(_ others: [Number]) -> Bool { others.contains { NSIntersectionRange($0.range, range).length > 0 } }
    }

    private static func numbers(from run: NSRange, in units: [UInt16]) -> [Number] {
        var number = Number(range: NSRange(location: run.location, length: 0)), out: [Number] = []
        func isDigit(_ index: Int) -> Bool { units.indices.contains(index) && (0x30...0x39).contains(units[index]) }
        for index in run.location..<NSMaxRange(run) {
            if units[index] == 0x0A { number.breaks += 1 }
            guard isDigit(index) else { continue }
            if index == run.location || !isDigit(index - 1) { number.groups.append(0) }
            number.digits.append(Int(units[index]) - 0x30)
            number.groups[number.groups.count - 1] += 1
            guard !isDigit(index + 1) else { continue }
            let closes = index + 1 < NSMaxRange(run) && units[index + 1] == 0x29
            number.range.length = index + (closes ? 2 : 1) - run.location
            out.append(number)
        }
        return out
    }

    private static func cardNumbers(from run: NSRange, in units: [UInt16]) -> [Number] {
        let cards = numbers(from: run, in: units).filter { number in
            let end = NSMaxRange(number.range), goesOn = end + 1 < units.count && [0x2D, 0x2E].contains(units[end])
                && (0x30...0x39).contains(units[end + 1])
            return isCard(number.digits) && number.breaks <= 1 && !goesOn
        }
        let oneLine = cards.filter { $0.breaks == 0 }
        let best = oneLine.last(where: \.hasUsualGroups)
            ?? oneLine.last { number in units[NSMaxRange(number.range)...].first { $0 != 0x20 && $0 != 0x09 }.map { $0 == 0x0A || $0 == 0x0D } ?? true }
            ?? cards.last(where: \.hasUsualGroups)
        return [best, cards.last { $0.range == run }].compactMap { $0 }
    }

    static func isCard(_ digits: [Int]) -> Bool {
        guard (13...19).contains(digits.count) else { return false }
        let prefix = digits.prefix(4).reduce(0) { $0 * 10 + $1 }
        let two = prefix / 100
        let issuer = digits[0] == 4 || (51...55).contains(two) || (2221...2720).contains(prefix) || two == 34 || two == 37
            || two == 36 || two == 38 || two == 30 || two == 35 || prefix == 6011 || (644...649).contains(prefix / 10)
            || two == 65 || two == 62
        guard issuer else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { total, item in
            let doubled = item.offset % 2 == 1 ? item.element * 2 : item.element
            return total + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }
}
