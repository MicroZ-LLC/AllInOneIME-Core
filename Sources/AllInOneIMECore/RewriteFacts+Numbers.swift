import Foundation

enum RewriteNumbers {
    private static let multiplier = "万|亿|千|百万|k\\b|K\\b|million\\b|billion\\b|thousand\\b"
    private static let unit = "%|个月|個月|分钟|分鐘|小时|小時|秒钟|天|周|年|元|块|塊|圆|人民币|个|個|人|岁|歲|次|页|頁|台|件|张|張|位|名|条|條|本|份|倍"
        + "|\\s?(?:percent|dollars?|USD|RMB|minutes?|mins?|hours?|hrs?|days?|weeks?|months?|years?|seconds?)\\b"
    private static let digits = rewritePattern("(US\\$|\\$|¥|€|£)?\\s?(?<![0-9])([0-9]{1,3}(?:,[0-9]{3})+(?![0-9])(?:\\.[0-9]+)?"
        + "|[0-9]+(?:\\.[0-9]+)*)(?:\\s?(\(multiplier)))?(\(unit))?")
    private static let chinesePercent = rewritePattern("百分之([零〇一二两兩三四五六七八九十百点]+|[0-9]+(?:\\.[0-9]+)?)")
    private static let chinese = rewritePattern("(?<![第零〇一二两兩三四五六七八九十百千万亿])([零〇一二两兩三四五六七八九十百千万亿]+)"
        + "(?=(个月|個月|个|個|点|號|号|日|天|周|年|小时|小時|分钟|分鐘|万元|元|块|塊|人|岁|歲|%|次|页|頁|倍))")
    private static let englishWord = "(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen"
        + "|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|million)"
    private static let english = rewritePattern("\\b\(englishWord)(?:(?:[- ]|\\s+and\\s+)(?:one|\(englishWord)))*\\b"
        + "(?:\\s?(percent|minutes?|hours?|days?|weeks?|months?|years?|seconds?|dollars?)\\b)?", ignoringCase: true)
    private static let listMarker = rewritePattern("(?<![^\\n])\\s*[0-9]{1,2}[.、)](?=\\s)")

    static func values(in text: RewriteText) -> [RewriteValue] {
        var reading = text
        for match in listMarker.map({ reading.matches($0) }) ?? [] { reading.mask(match.range) }
        var out: [RewriteValue] = []
        func take(_ values: [RewriteValue]) {
            out += values
            values.forEach { reading.mask($0.range) }
        }
        take((chinesePercent.map { reading.matches($0) } ?? []).compactMap { match in
            match.groups[1].flatMap { Double($0) ?? chineseValue($0) }.map {
                value($0, percent: true, currency: nil, unit: nil, range: match.range, text: reading)
            }
        })
        take((digits.map { reading.matches($0) } ?? []).compactMap { digitValue($0, reading) })
        take((chinese.map { reading.matches($0) } ?? []).compactMap { chineseCount($0, reading) })
        take((english.map { reading.matches($0) } ?? []).compactMap { englishValue($0, reading) })
        return out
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
        let suffix = match.groups[4]?.trimmingCharacters(in: .whitespaces)
        let meaning = unitMeaning(suffix)
        let currency = currencyName(match.groups[1]) ?? meaning.currency
        if written.filter({ $0 == "." }).count > 1 {
            return RewriteValue(kind: .number, meaning: .number(written, percent: false, currency: nil, unit: nil),
                                written: text.written(range), range: range)
        }
        guard let number = Double(written) else { return nil }
        return value(number * scale(match.groups[3]), percent: meaning.percent, currency: currency, unit: meaning.unit,
                     range: range, text: text)
    }

    private static func chineseCount(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let written = match.groups[1], let next = match.groups[2] else { return nil }
        if written == "一", "个個下些点起样定直般边次".contains(next) { return nil }
        if ["万", "亿", "千", "百"].contains(written) || written == "万一" { return nil }
        guard let number = chineseValue(written) else { return nil }
        var meaning = unitMeaning(next)
        if next == "万元" { meaning = (false, "CNY", nil) }
        let range = match.range.lowerBound..<match.range.upperBound + next.count
        return value(next == "万元" ? number * 10_000 : number, percent: meaning.percent, currency: meaning.currency,
                     unit: meaning.unit, range: range, text: text)
    }

    private static func englishValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let whole = match.groups[0]?.lowercased() else { return nil }
        let words = whole.split { $0 == " " || $0 == "-" }.map(String.init)
        var total = 0, current = 0
        for word in words {
            if let small = englishSmall.firstIndex(of: word) {
                current += small
            } else if let ten = englishTens.firstIndex(of: word) {
                current += (ten + 2) * 10
            } else if word == "hundred" {
                current = max(current, 1) * 100
            } else if word == "thousand" || word == "million" {
                total += max(current, 1) * (word == "thousand" ? 1_000 : 1_000_000)
                current = 0
            }
        }
        let meaning = unitMeaning(match.groups[1]?.lowercased())
        var range = match.range
        if let unit = match.groups[1], meaning.percent == false, meaning.currency == nil {
            range = range.lowerBound..<range.upperBound - unit.count
            while range.count > 1, text.masked[range.upperBound - 1] == " " { range = range.dropLast() }
        }
        return value(Double(total + current), percent: meaning.percent, currency: meaning.currency, unit: meaning.unit,
                     range: range, text: text)
    }

    private static let englishSmall = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
                                       "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let englishTens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    private static func value(_ number: Double, percent: Bool, currency: String?, unit: String?, range: Range<Int>,
                              text: RewriteText) -> RewriteValue {
        let key = number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
        return RewriteValue(kind: .number, meaning: .number(key, percent: percent, currency: currency, unit: unit),
                            written: text.written(range), range: range)
    }

    private static func unitMeaning(_ unit: String?) -> (percent: Bool, currency: String?, unit: String?) {
        guard let unit = unit?.lowercased() else { return (false, nil, nil) }
        if unit == "%" || unit == "percent" { return (true, nil, nil) }
        if ["元", "块", "塊", "圆", "人民币", "rmb"].contains(unit) { return (false, "CNY", nil) }
        if unit.hasPrefix("dollar") || unit == "usd" { return (false, "USD", nil) }
        let kinds: [(String, [String])] = [
            ("month", ["个月", "個月", "month"]), ("minute", ["分钟", "分鐘", "min"]), ("hour", ["小时", "小時", "hour", "hr"]),
            ("second", ["秒", "second"]), ("day", ["天", "day"]), ("week", ["周", "week"]), ("year", ["年", "year"]),
        ]
        return (false, nil, kinds.first { $0.1.contains { unit.hasPrefix($0) } }?.0)
    }

    private static func currencyName(_ symbol: String?) -> String? {
        switch symbol {
        case "$", "US$": return "USD"
        case "¥": return "CNY"
        case "€": return "EUR"
        case "£": return "GBP"
        default: return nil
        }
    }

    private static func scale(_ word: String?) -> Double {
        switch word?.lowercased() {
        case "万": return 1e4
        case "亿": return 1e8
        case "百万", "million": return 1e6
        case "billion": return 1e9
        case "千", "k", "thousand": return 1e3
        default: return 1
        }
    }

    static func chineseValue(_ written: String) -> Double? {
        let digits: [Character: Double] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "兩": 2, "三": 3, "四": 4, "五": 5, "六": 6,
                                           "七": 7, "八": 8, "九": 9]
        let units: [Character: Double] = ["十": 10, "百": 100, "千": 1_000]
        var total = 0.0, section = 0.0, digit: Double?, spelled = ""
        for character in written {
            if let value = digits[character] {
                digit = value
                spelled += String(Int(value))
            } else if let unit = units[character] {
                section += (digit ?? 1) * unit
                digit = nil
            } else if character == "万" || character == "亿" {
                total = (total + section + (digit ?? 0)) * (character == "万" ? 1e4 : 1e8)
                (section, digit) = (0, nil)
            } else {
                return nil
            }
        }
        if spelled.count == written.count { return Double(spelled) }
        return total + section + (digit ?? 0)
    }
}
