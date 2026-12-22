import Foundation

enum RewriteHalves {
    private static let numerals = "[一二两兩三四五六七八九十]"
    private static let count = "(?<![0-9])[0-9]+|(?<!\(numerals))\(numerals)+"
    private static let unit = "\(RewriteUnits.han)|月"
    static let counted = rewritePattern("(\(count))\\s?[个個]?半(\(unit))")
    static let trailing = rewritePattern("(\(count))\\s?(\(unit))半(?![价價夜数數途天年个個小载載])")
    static let alone = rewritePattern("(?<![上下大一])半[个個]?(\(unit))")
    private static let halved: Set<String> = ["minute", "day", "week", "month", "km", "kg", "jin"]

    static func countedValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        value(match.groups[1], match.groups[2], match, text)
    }

    static func trailingValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard isHalved(match.groups[2]) else { return nil }
        return value(match.groups[1], match.groups[2], match, text)
    }

    static func aloneValue(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let written = match.groups[1], isHalved(written) else { return nil }
        var found = value("0", written, match, text)
        found?.isGuess = written == "天"
        return found
    }

    private static func isHalved(_ written: String?) -> Bool {
        RewriteUnits.unit(written == "月" ? "个月" : written).measure.map { halved.contains($0.name) } ?? false
    }

    private static func value(_ count: String?, _ unit: String?, _ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        guard let count, let number = Double(count) ?? RewriteNumbers.chineseValue(count) else { return nil }
        return RewriteNumbers.value(number + 0.5, RewriteUnits.unit(unit == "月" ? "个月" : unit), range: match.range, text: text)
    }
}
