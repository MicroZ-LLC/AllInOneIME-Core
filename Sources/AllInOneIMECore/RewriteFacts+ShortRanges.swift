import Foundation

enum RewriteShortRanges {
    private static let digit = "[1-9一二两兩三四五六七八九]"
    static let pattern = rewritePattern("(?<![0-9.\\-~/:第零〇一二两兩三四五六七八九十百千万亿])(?:([一二两兩三四五六七八九])([二两兩三四五六七八九])"
        + "|(\(digit))\\s?(?:-|~|～|—|–|到|至)\\s?(\(digit)))(?![0-9.零〇一二两兩三四五六七八九十百千万亿])\\s?(\(RewriteUnits.han)(?![级級职職]))")

    static func value(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let low = count(match.groups[1] ?? match.groups[3]), let high = count(match.groups[2] ?? match.groups[4]),
              high == low + 1 else { return nil }
        let unit = RewriteUnits.unit(match.groups[5])
        let meaning = RewriteValue.Meaning.number("\(low)-\(high)", percent: false, currency: unit.currency, unit: unit.measure)
        var found = RewriteValue(kind: .number, meaning: meaning, written: text.written(match.range), range: match.range)
        found.isGuess = match.groups[1] != nil
        return found
    }

    private static func count(_ written: String?) -> Int? {
        written.flatMap { Int($0) ?? RewriteNumbers.chineseValue($0).map { Int($0) } }
    }
}
