import Foundation

enum RewriteSigns {
    private static let numerals = "零〇一二两兩三四五六七八九十百千万亿"
    private static let afterNumber = "[0-9\(numerals)|%]|\(RewriteUnits.han)"
    private static let free = "(?<![A-Za-z0-9._/#|%\\-−\(numerals)])(?<!\(RewriteUnits.han))(?<!(?:\(afterNumber))\\s{1,3})"
    private static let sign = rewritePattern("(?:零下\\s?|\(free)(?:(?i:\\bminus)\\s?|[-−]))$")
    static let belowZero = rewritePattern("(?<=零下)\\s?([\(numerals)]+(?:点[零一二三四五六七八九]+)?)")
    private static let longest = 10

    static func belowZeroValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        match.groups[1].flatMap(RewriteNumbers.chineseValue).map {
            RewriteNumbers.value($0, RewriteUnits.Unit(), range: match.range, text: text)
        }
    }

    static func signed(_ found: RewriteValue, in text: RewriteText) -> RewriteValue {
        guard case let .number(number, percent, currency, unit) = found.meaning, number != "0" else { return found }
        let start = found.range.lowerBound
        let before = String(text.masked[max(0, start - longest)..<start])
        guard let match = sign?.firstMatch(in: before, range: NSRange(before.startIndex..., in: before)),
            let written = Range(match.range, in: before)
        else { return found }
        var value = found
        value.meaning = .number("-" + number, percent: percent, currency: currency, unit: unit)
        value.range = start - before[written].count..<found.range.upperBound
        value.written = text.written(value.range)
        return value
    }
}
