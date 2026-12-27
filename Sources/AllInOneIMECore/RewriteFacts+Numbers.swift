import Foundation

enum RewriteNumbers {
    private static let numeral = "零〇一二两兩俩三四五六七八九十百千万亿"
    private static let several = "(?:\\s?[个個]?多(?![个個]?[少久么麼]))?"
    private static let rangeTail = rewritePattern("^\\s?(?:到|至|-|~|～|—)\\s?[0-9\(numeral)]")
    private static let enumerator = rewritePattern(
        "[(（][0-9]{1,2}[)）]|(?<=[：:；;。，,]) ?[0-9]{1,2}[)）]"
            + "|(?<![A-Za-z0-9])(?:24/7|1:1|1-on-1)(?![A-Za-z0-9])")
    private static let multiplier = "万|亿|千(?![米克])|百万|[wW](?![A-Za-z])|k(?![A-Za-z])|K(?![A-Za-z])|million\\b|billion\\b|thousand\\b"
    private static let mixed = rewritePattern(
        "(?<![0-9.A-Za-z])([0-9]{1,4}(?:(?:[百千万亿]{1,2}[0-9]{1,4}(?![0-9.:年月号號点點天周週次分秒小]))+[百千万亿]{0,2}"
            + "|[百千万亿]{2}))(?:\\s?(\(RewriteUnits.pattern)))?")
    private static let digits = rewritePattern(
        "(US\\$|HK\\$|\\$|¥|￥|€|£)?\\s?(?<![0-9])([0-9]{1,3}(?:,[0-9]{3})+(?![0-9])(?:\\.[0-9]+)?"
            + "|[0-9]+(?:\\.[0-9]+)*)\(several)(?:\\s?(\(multiplier))|((?<=[$£€¥￥][0-9]{1,12})[MB](?![A-Za-z])))?(?:\\s?(\(RewriteUnits.pattern)))?"
    )
    private static let code = rewritePattern("(?<![A-Za-z0-9])(?![Vv][0-9])[A-Z]{1,2}[0-9]{1,3}(?![A-Za-z0-9]|\\.[0-9])")
    private static let chinesePercent = rewritePattern("百分之([\(numeral)点]+|[0-9]+(?:\\.[0-9]+)?)")
    private static let chinese = rewritePattern(
        "(?<![\(numeral)])(第)?([\(numeral)]+(?:点[零一二三四五六七八九]+(?=\\s?\(RewriteUnits.han)))?)\(several)(?:\\s?(\(RewriteUnits.han)(?![级級职職])))?"
    )
    private static let listMarker = rewritePattern("(?<![^\\n])[^\\S\\n]*[0-9]{1,2}[.、)](?=\\s)")

    static func values(in text: RewriteText) -> [RewriteValue] {
        var reading = text
        for marker in [listMarker, enumerator] {
            for match in marker.map({ reading.matches($0) }) ?? [] { reading.mask(match.range) }
        }
        var out: [RewriteValue] = []
        let rules: [(NSRegularExpression?, (RewriteText.Match, RewriteText) -> RewriteValue?)] = [
            (chinesePercent, percentValue), (RewriteHalves.counted, RewriteHalves.countedValue),
            (RewriteHalves.trailing, RewriteHalves.trailingValue), (RewriteHalves.alone, RewriteHalves.aloneValue),
            (RewriteShortRanges.pattern, RewriteShortRanges.value), (mixed, mixedValue),
            (code, codeValue), (digits, digitValue), (chinese, chineseCount),
            (RewriteEnglishNumbers.pattern, RewriteEnglishNumbers.value),
            (RewriteEnglishNumbers.ordinals, RewriteEnglishNumbers.ordinalValue), (pair, pairValue),
            (RewriteSigns.belowZero, RewriteSigns.belowZeroValue),
        ]
        for (regex, read) in rules {
            let values = (regex.map { reading.matches($0) } ?? []).compactMap { read($0, reading) }
            out += values
            values.forEach { reading.mask($0.range) }
        }
        return out.map { RewriteSigns.signed($0, in: text) }
    }

    private static func percentValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        match.groups[1].flatMap { Double($0) ?? chineseValue($0) }.map {
            value($0, RewriteUnits.Unit(percent: true), range: match.range, text: text)
        }
    }

    private static func mixedValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        match.groups[1].flatMap(chineseValue).map {
            value($0, RewriteUnits.unit(match.groups[2]), range: match.range, text: text)
        }
    }

    private static func codeValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        match.groups[0].map { word($0, range: match.range, text: text) }
    }

    private static func word(_ key: String, range: Range<Int>, text: RewriteText) -> RewriteValue {
        RewriteValue(
            kind: .number, meaning: .number(key, percent: false, currency: nil, unit: nil),
            written: text.written(range), range: range)
    }

    private static func digitValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard var written = match.groups[2] else { return nil }
        var range = match.range
        while range.count > 1, text.masked[range.lowerBound] == " " { range = range.dropFirst() }
        if match.groups[1] == nil, range.lowerBound > 0 {
            let before = text.masked[range.lowerBound - 1]
            if before.isASCII, before.isLetter, before != "v", before != "V" { return nil }
        }
        written.removeAll { $0 == "," }
        if written.filter({ $0 == "." }).count > 1 { return word(written, range: range, text: text) }
        guard let number = Double(written) else { return nil }
        var unit = RewriteUnits.unit(match.groups[5])
        unit.currency = currencyName(match.groups[1]) ?? unit.currency
        return value(number * scale(match.groups[3] ?? match.groups[4]), unit, range: range, text: text)
    }

    private static func chineseCount(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let written = match.groups[2], let first = written.first, !"百千万亿".contains(first) else { return nil }
        let ordinal = match.groups[1] != nil, next = match.groups[3]
        let bare = next == nil && written.count > 1 && written.contains { "百千万亿".contains($0) }
        let after = text.masked[match.range.upperBound...].prefix(3)
        let ranged = next == nil && rangeTail.map { isFound($0, in: String(after)) } == true
        guard ordinal || next != nil || bare || ranged, !isApproximate(written), let number = chineseValue(written) else { return nil }
        if ordinal && next == nil && after.first == "方" || bare && after.starts(with: "火急") { return nil }
        let unit = RewriteUnits.unit(next)
        var found = value(number, unit, range: match.range, text: text)
        let listed = ordinal && next == nil && after.first.map { "，,、：:".contains($0) } == true
        let vague =
            "两兩".contains(written) && match.range.lowerBound > 0
            && "过過前这這那头頭".contains(text.masked[match.range.lowerBound - 1])
        found.isGuess = vague || listed || written == "一" && !unit.percent && (unit.currency == nil || next == "块" || next == "塊")
        return found
    }

    private static let pair = rewritePattern("[俩仨]")

    private static func pairValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        var found = value(match.groups[0] == "仨" ? 3 : 2, RewriteUnits.unit("个"), range: match.range, text: text)
        found.isGuess = true
        return found
    }

    private static func isFound(_ pattern: NSRegularExpression, in text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func isApproximate(_ written: String) -> Bool {
        let digits = "一二两兩三四五六七八九"
        return zip(written, written.dropFirst()).contains { digits.contains($0) && digits.contains($1) }
    }

    static func value(_ number: Double, _ unit: RewriteUnits.Unit, range: Range<Int>, text: RewriteText) -> RewriteValue {
        let key = number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
        return RewriteValue(
            kind: .number,
            meaning: .number(key, percent: unit.percent, currency: unit.currency, unit: unit.measure),
            written: text.written(range), range: range)
    }

    private static func currencyName(_ symbol: String?) -> String? {
        switch symbol {
        case "$", "US$": return "USD"
        case "HK$": return "HKD"
        case "¥", "￥": return RewriteUnits.yenSign
        case "€": return "EUR"
        case "£": return "GBP"
        default: return nil
        }
    }

    private static func scale(_ word: String?) -> Double {
        switch word?.lowercased() {
        case "万", "w": return 1e4
        case "亿": return 1e8
        case "百万", "million", "m": return 1e6
        case "billion", "b": return 1e9
        case "千", "k", "thousand": return 1e3
        default: return 1
        }
    }

    private static let exactDigits = 15

    static func chineseValue(_ written: String) -> Double? {
        let parts = written.split(separator: "点", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return chineseWhole(written) }
        let decimals = parts[1].prefix(exactDigits)
        guard let whole = chineseWhole(String(parts[0])), let fraction = chineseWhole(String(decimals)), max(whole, fraction) < 1e15
        else { return nil }
        return Double("\(Int(whole)).\(String(repeating: "0", count: decimals.prefix { "零〇".contains($0) }.count))\(Int(fraction))")
    }

    private static func chineseWhole(_ written: String) -> Double? {
        let digits: [Character: Double] = [
            "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "兩": 2, "俩": 2, "三": 3, "四": 4, "五": 5, "六": 6,
            "七": 7, "八": 8, "九": 9,
        ]
        let units: [Character: Double] = ["十": 10, "百": 100, "千": 1_000]
        let places: [Character: Double] = ["百": 100, "千": 1_000, "万": 10_000, "亿": 100_000_000]
        var high = 0.0, total = 0.0, section = 0.0, digit: Double?, spelled = "", arabic = false
        for character in written {
            if character.isASCII, let value = character.wholeNumberValue {
                digit = (arabic ? (digit ?? 0) * 10 : 0) + Double(value)
                spelled += String(value)
            } else if let value = digits[character] {
                digit = value
                spelled += String(Int(value))
            } else if let unit = units[character] {
                section += (digit ?? 1) * unit
                digit = nil
            } else if character == "万" {
                total = (total + section + (digit ?? 0)) * 1e4
                (section, digit) = (0, nil)
            } else if character == "亿" {
                high = (high + total + section + (digit ?? 0)) * 1e8
                (total, section, digit) = (0, 0, nil)
            } else {
                return nil
            }
            arabic = character.isASCII
        }
        if spelled.count == written.count { return Double(spelled) }
        if let last = digit, let place = written.dropLast().last.flatMap({ places[$0] }) {
            return high + total + section + last * place / 10
        }
        return high + total + section + (digit ?? 0)
    }
}
