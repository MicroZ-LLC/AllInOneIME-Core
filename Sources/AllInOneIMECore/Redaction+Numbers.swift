import Foundation

extension Redaction {
    private static let gap = #"(?:[ \-]|[ \t]*\r?\n[ \t]*)"#

    static let card = expression(
        #"(?<![0-9])(?<![0-9][\-.])[0-9](?:"# + gap + #"?[0-9]){12,18}(?![0-9]|[\-.](?!"# + momentPattern + #")[0-9](?![0-9]?/[0-9]{2}))"#)
    static let internationalPhone = try! NSRegularExpression(
        pattern:
            #"(?<![A-Za-z0-9_+])\+[0-9]{1,3}(?:"# + gap + #"?\(?[0-9]{1,4}\)?){2,7}(?![0-9])"#)
    private static func expression(_ pattern: String) -> NSRegularExpression {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { preconditionFailure("A fixed pattern is always valid") }
        return expression
    }

    static let phones: [NSRegularExpression] = [
        #"(?:\([0-9]{3}\) ?|[0-9]{3}(?:[.]|"# + gap + #"))[0-9]{3}(?:[.]|"# + gap + #")[0-9]{4}"#,
        #"1[3-9][0-9](?:"# + gap + #"?[0-9]{4}){2}"#,
        #"0[0-9]{1,4}"# + gap + #"[0-9]{3,4}"# + gap + #"?[0-9]{3,4}"#,
    ].compactMap { try? NSRegularExpression(pattern: beforeAPhone + $0 + #"(?![0-9]|[.\-][0-9])"#) }
    private static let beforeAPhone =
        #"(?<![A-Za-z0-9+])(?:(?<![_.#/\-])|(?<=[0-9]{4}/)|(?<=(?:[.\p{Pe}\p{Pf}\p{M}\p{Han}]|[^\P{L}A-Za-z]|"#
        + #"(?i:tel|phone|mobile|mob|cell|fax|hp))[_.#/\-]))"#

    private static let momentPattern = {
        let year = "(?:19|20)[0-9]{2}", month = "(?:0?[1-9]|1[0-2])", day = "(?:0?[1-9]|[12][0-9]|3[01])"
        let digits = #"\#(year)([\-/.])\#(month)\1\#(day)|\#(day)([\-/.])\#(day)\2\#(year)|(?:[01]?[0-9]|2[0-4]):[0-5][0-9]"#
        let words = #"\#(year)[ \t]*[年년]|\#(month)[ \t]*[月월][ \t]*\#(day)[ \t]*[日号號일]"#
        return #"(?<![0-9])(?:(?:\#(digits))(?![0-9])|\#(words))"#
    }()
    private static let moment = try? NSRegularExpression(pattern: momentPattern)

    private static let phoneLengths = [
        "1": 11, "7": 11, "33": 11, "34": 11, "44": 12, "61": 11, "65": 10, "81": 12, "82": 12, "86": 13, "91": 12,
        "852": 11, "853": 11, "886": 12,
    ]

    static func numbers(in text: String, settings: RedactionSettings) -> [Found] {
        let units = Array(text.utf16)
        let moments = Places(moment?.matches(in: text, range: NSRange(location: 0, length: units.count)).map(\.range) ?? [])
        return withMostDigits(
            (settings.cards ? cards(in: text, units, moments) : [])
                + (settings.phones ? phones(in: text, units, moments) : []), in: units)
    }

    private static func cards(in text: String, _ units: [UInt16], _ moments: Places) -> [Number] {
        let cards = overlappingMatches(of: card, in: text).flatMap { cardNumbers(from: $0.range, in: units) }
            .filter { !isTiedToADate($0, in: units, moments) }
        let usual = cards.filter(\.hasUsualGroups), oneLine = usual.filter { $0.breaks == 0 }
        let beside = Places(oneLine.map(\.range))
        let known = oneLine + usual.filter { $0.breaks > 0 && !beside.touch($0.range) }, taken = Places(known.map(\.range))
        return known.map { $0.found(.card, sure: $0.breaks == 0) }
            + cards.filter { !$0.hasUsualGroups && !taken.touch($0.range) }.map { $0.found(.card) }
    }

    private static func phones(in text: String, _ units: [UInt16], _ moments: Places) -> [Number] {
        let local = phones.flatMap { overlappingMatches(of: $0, in: text) }.compactMap { match -> Number? in
            guard let number = numbers(from: match.range, in: units).last, (9...15).contains(number.digits.count), number.breaks <= 1 else {
                return nil
            }
            guard moments.touch(number.range) else {
                return number.found(.phone, standsAlone: number.breaks == 0 && startsAWord(number.range.location, in: units))
            }
            return numbers(from: moments.past(match.range, in: units), in: units).last { !moments.touch($0.range) }?.found(.phone)
        }
        let international = overlappingMatches(of: internationalPhone, in: text).flatMap { match in
            let phones = numbers(from: match.range, in: units).filter {
                (8...15).contains($0.digits.count) && $0.breaks <= 1 && !moments.touch($0.range)
            }
            let line = phones.filter { $0.breaks == 0 }
            if let whole = line.last(where: \.isWholePhone) { return [whole.found(.phone, sure: true, standsAlone: true)] }
            let ends = line.last.map { isBeforeADateOrClock(NSMaxRange($0.range), in: units) } ?? false
            return (ends ? line : phones).enumerated().map { $1.found(.phone, standsAlone: $0 == 0 && $1.breaks == 0) }
        }
        return international + local
    }

    private static func startsAWord(_ place: Int, in units: [UInt16]) -> Bool {
        let before = units[..<place].suffix(2)
        guard let last = before.last else { return true }
        let isColon = last == 0x3A || last == 0xFF1A
        return !isColon || before.count == 1 || !(0x30...0x39).contains(before[before.startIndex])
    }

    private static func withMostDigits(_ numbers: [Number], in units: [UInt16]) -> [Found] {
        let sorted = numbers.sorted { NSMaxRange($0.range) < NSMaxRange($1.range) }
        var best = [0], before: [Int] = []
        for (index, number) in sorted.enumerated() {
            before.append((sorted[..<index].lastIndex { NSMaxRange($0.range) <= number.range.location } ?? -1) + 1)
            best.append(max(best[index], best[before[index]] + number.digits.count * (number.isSure ? 4 : 2) - number.breaks))
        }
        var out: [Found] = [], index = sorted.count
        while index > 0 {
            if best[index] == best[index - 1] {
                index -= 1
            } else {
                out.append(Found(kind: sorted[index - 1].kind, range: sorted[index - 1].range))
                index = before[index - 1]
            }
        }
        return out + cutNumbers(among: numbers, by: out, in: units)
    }

    private static func cutNumbers(among numbers: [Number], by kept: [Found], in units: [UInt16]) -> [Found] {
        let kept = kept.sorted { $0.range.location < $1.range.location }
        let whole = numbers.filter { $0.kind == .phone ? $0.standsAlone : $0.isSure }.sorted { $0.range.location < $1.range.location }
        var next = 0
        return whole.filter { number in
            while next < kept.count, NSMaxRange(kept[next].range) <= number.range.location { next += 1 }
            let end = NSMaxRange(number.range)
            var place = number.range.location
            for found in kept[next...].prefix(while: { $0.range.location < end }) {
                if holdsPart(units, from: place, to: found.range.location) { return true }
                place = NSMaxRange(found.range)
            }
            return holdsPart(units, from: place, to: end)
        }.map { Found(kind: $0.kind, range: $0.range) }
    }

    private static func holdsPart(_ units: [UInt16], from start: Int, to end: Int) -> Bool {
        start < end && units[start..<end].contains { (0x30...0x39).contains($0) || $0 == 0x2B }
    }

    private static func isBeforeADateOrClock(_ end: Int, in units: [UInt16]) -> Bool {
        written(units[end...].prefix(80))
            .prefixMatch(
                of:
                    /[ \t]*\R[ \t]*(?:(?:[01]?[0-9]|2[0-4])(?:[ \t]*[點点時时시]|[ \t]*[:：][ \t]*[0-5][0-9])|(?:0?[1-9]|1[0-2])[ \t]*[月월]|(?:0?[1-9]|[12][0-9]|3[01])(?:\/[0-9]|[ \t]*[日号號일])|(?:19|20)[0-9]{2}(?:\/[0-9]|-[0-9]{1,2}-[0-9]|[ \t]*[年년]))/
            ) != nil
    }

    private static func isTiedToADate(_ number: Number, in units: [UInt16], _ moments: Places) -> Bool {
        if number.breaks > 0, endsADateOrClock(number, in: units) || isBeforeADateOrClock(number.firstLineEnd, in: units) { return true }
        return !number.hasUsualGroups && moments.touch(number.range)
    }

    private static func endsADateOrClock(_ number: Number, in units: [UInt16]) -> Bool {
        let start = number.range.location
        guard start > 1, number.firstLineEnd - start <= 2, (0x30...0x39).contains(units[start - 2]) else { return false }
        return [0x3A, 0x2F, 0xFF1A, 0x70B9, 0x9EDE].contains(units[start - 1])
    }

    private static func written(_ units: ArraySlice<UInt16>) -> String { String(decoding: units, as: UTF16.self) }

    private struct Number {
        var range: NSRange
        var digits: [Int] = []
        var groups: [Int] = []
        var breaks = 0
        var firstLineEnd = 0
        var kind = Kind.phone
        var isSure = false
        var standsAlone = false
        var goesOnAsADate = false

        var hasUsualGroups: Bool {
            groups.count == 1 || [[4, 4, 4, 4], [4, 4, 4, 4, 3], [4, 6, 5], [4, 6, 4], [6, 13]].contains(groups)
                || !goesOnAsADate && [[4, 4, 4, 1], [4, 4, 4, 2], [4, 4, 4, 3], [4, 4, 4, 4, 1], [4, 4, 4, 4, 2]].contains(groups)
        }
        var isWholePhone: Bool {
            let digits = digits.map(String.init).joined()
            return Redaction.phoneLengths.contains { digits.hasPrefix($0.key) && digits.count == $0.value }
        }
        func found(_ kind: Kind, sure: Bool = false, standsAlone: Bool = false) -> Number {
            var number = self
            (number.kind, number.isSure, number.standsAlone) = (kind, sure, standsAlone)
            return number
        }
    }

    private struct Places {
        let starts: [Int]
        var ends: [Int] = []

        init(_ ranges: [NSRange]) {
            let ranges = ranges.sorted { $0.location < $1.location }
            starts = ranges.map(\.location)
            for range in ranges { ends.append(max(ends.last ?? 0, NSMaxRange(range))) }
        }

        private func end(before place: Int) -> Int {
            var low = 0, high = starts.count
            while low < high {
                let middle = (low + high) / 2
                if starts[middle] < place { low = middle + 1 } else { high = middle }
            }
            return low > 0 ? ends[low - 1] : 0
        }

        func touch(_ range: NSRange) -> Bool { end(before: NSMaxRange(range)) > range.location }

        func past(_ range: NSRange, in units: [UInt16]) -> NSRange {
            let start = (max(end(before: range.location + 1), range.location)..<NSMaxRange(range)).first {
                (0x30...0x39).contains(units[$0])
            }
            return NSRange(start.map { $0..<NSMaxRange(range) } ?? 0..<0)
        }
    }

    private static let dateMarks = Set("/:：月월日号號일年년點点時时시-".utf16)

    private static func numbers(from run: NSRange, in units: [UInt16]) -> [Number] {
        var number = Number(range: NSRange(location: run.location, length: 0)), out: [Number] = []
        func isDigit(_ index: Int) -> Bool { units.indices.contains(index) && (0x30...0x39).contains(units[index]) }
        for index in run.location..<NSMaxRange(run) {
            if units[index] == 0x0A {
                if number.breaks == 0 { number.firstLineEnd = NSMaxRange(number.range) }
                number.breaks += 1
            }
            guard isDigit(index) else { continue }
            if index == run.location || !isDigit(index - 1) { number.groups.append(0) }
            number.digits.append(Int(units[index]) - 0x30)
            number.groups[number.groups.count - 1] += 1
            guard !isDigit(index + 1) else { continue }
            let closes = index + 1 < NSMaxRange(run) && units[index + 1] == 0x29
            number.range.length = index + (closes ? 2 : 1) - run.location
            number.goesOnAsADate = units[(index + 1)...].first { $0 != 0x20 && $0 != 0x09 }.map(dateMarks.contains) ?? false
            out.append(number)
        }
        return out
    }

    private static func cardNumbers(from run: NSRange, in units: [UInt16]) -> [Number] {
        let cards = numbers(from: run, in: units).filter { number in
            let end = NSMaxRange(number.range),
                goesOn =
                    end + 1 < units.count && [0x2D, 0x2E].contains(units[end])
                    && (0x30...0x39).contains(units[end + 1])
            return isCard(number.digits) && number.breaks <= 1
                && (!goesOn || units[(end + 2)...].prefix(2).contains(0x2F) || number.hasUsualGroups && isMoment(at: end + 1, in: units))
        }
        let oneLine = cards.filter { $0.breaks == 0 }
        let usual = oneLine.filter(\.hasUsualGroups)
        let best =
            usual.isEmpty
            ? oneLine.last { number in
                units[NSMaxRange(number.range)...].first { $0 != 0x20 && $0 != 0x09 }.map { $0 == 0x0A || $0 == 0x0D } ?? true
            }
                ?? cards.last(where: \.hasUsualGroups)
            : nil
        return usual + [best, cards.last { $0.range == run }].compactMap { $0 }
    }

    private static func isMoment(at start: Int, in units: [UInt16]) -> Bool {
        let text = written(units[start...].prefix(24))
        return moment?.firstMatch(in: text, options: .anchored, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func isCard(_ digits: [Int]) -> Bool {
        guard (13...19).contains(digits.count) else { return false }
        let prefix = digits.prefix(4).reduce(0) { $0 * 10 + $1 }
        let two = prefix / 100
        let issuer =
            digits[0] == 4 || (51...55).contains(two) || (2221...2720).contains(prefix) || two == 34 || two == 37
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
