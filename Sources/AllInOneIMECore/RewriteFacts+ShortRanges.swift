import Foundation

enum RewriteShortRanges {
    private static let digit = "[1-9一二两兩三四五六七八九]"
    private static let scale = "(?:十|百|千(?![米克])|万|亿)+"
    private static let more = "[0-9.零〇一二两兩三四五六七八九十百千万亿]"
    private static let unscaled = "[0-9.零〇一二两兩三四五六七八九十百万亿]|千(?![米克])"
    private static let unit = "(\(RewriteUnits.han)(?![级級职職]))"
    static let pattern = rewritePattern(
        "(?<![0-9.\\-~/:第零〇一二两兩三四五六七八九十百千万亿])(?:([一二两兩三四五六七八九])([二两兩三四五六七八九])"
            + "|(\(digit))\\s?(?:-|~|～|—|–|到|至)\\s?(\(digit)))"
            + "(?:(\(scale))(?!\(more))(?:(?:\\s?[个個]?多)?\\s?\(unit))?|(?!\(unscaled))\\s?\(unit))")

    static func value(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let low = count(match.groups[1] ?? match.groups[3]), let high = count(match.groups[2] ?? match.groups[4]),
            high == low + 1 || match.groups[1] != nil && low == 3 && high == 5
        else { return nil }
        let unit = RewriteUnits.unit(match.groups[6] ?? match.groups[7])
        let scale = match.groups[5] ?? ""
        guard let from = count("\(low)\(scale)"), let to = count("\(high)\(scale)") else { return nil }
        let meaning = RewriteValue.Meaning.number("\(from)-\(to)", percent: false, currency: unit.currency, unit: unit.measure)
        var found = RewriteValue(kind: .number, meaning: meaning, written: text.written(match.range), range: match.range)
        found.isGuess = match.groups[1] != nil
        return found
    }

    static func spread(_ values: [RewriteValue], against others: [RewriteValue]) -> [RewriteValue] {
        values.flatMap { value -> [RewriteValue] in
            guard value.isShortRange, case let .number(range, percent, currency, unit) = value.meaning,
                !others.contains(where: value.isKept)
            else { return [value] }
            let ends = range.split(separator: "-").map { end in
                var found = value
                found.meaning = .number(String(end), percent: percent, currency: currency, unit: unit)
                found.isGuess = false
                return found
            }
            return ends.allSatisfy { end in others.contains(where: end.isKept) } ? ends : [value]
        }
    }

    private static func count(_ written: String?) -> Int? {
        written.flatMap { Int($0) ?? RewriteNumbers.chineseValue($0).flatMap { Int(exactly: $0) } }
    }
}
