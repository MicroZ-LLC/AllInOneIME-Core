import Foundation

enum RewriteEnglishNumbers {
    private static let word = "(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen"
        + "|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|million)"
    private static let count = "(?:one|\(word))(?:(?:[- ]|\\s+and\\s+)(?:one|\(word)))*\\b|an?\\b"
    private static let andHalf = "(\\s+and\\s+a\\s+half\\b)?"
    static let pattern = rewritePattern("\\b(?:(?i:(half)\\s+an?)\\s+(\(RewriteUnits.latin))"
        + "|((?i:\(count)))\(andHalf)(?:[- \\t]?(\(RewriteUnits.latin)))?\(andHalf))")
    private static let small = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
                                "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    static func value(_ match: RewriteText.Match, _ text: RewriteText) -> RewriteValue? {
        if match.groups[1] != nil {
            return RewriteNumbers.value(0.5, RewriteUnits.unit(match.groups[2]), range: match.range, text: text)
        }
        guard let written = match.groups[3]?.lowercased() else { return nil }
        let article = written == "a" || written == "an", half = match.groups[4] != nil || match.groups[6] != nil
        let unit = RewriteUnits.unit(match.groups[5])
        if (article || written == "one") && match.groups[5] == nil { return nil }
        var range = match.range
        if let name = match.groups[5], !article, written != "one", !half, !unit.percent, unit.currency == nil {
            range = range.lowerBound..<range.upperBound - name.count
            while range.count > 1, " -".contains(text.masked[range.upperBound - 1]) { range = range.dropLast() }
        }
        let number = (article ? 1 : total(of: written)) + (half ? 0.5 : 0)
        var found = RewriteNumbers.value(number, unit, range: range, text: text)
        found.isGuess = !half && (article || written == "one" && !unit.percent && unit.currency == nil)
        return found
    }

    private static func total(of written: String) -> Double {
        var total = 0, current = 0
        for word in written.split(whereSeparator: { " -\t\n".contains($0) }).map(String.init) {
            if let value = small.firstIndex(of: word) {
                current += value
            } else if let ten = tens.firstIndex(of: word) {
                current += (ten + 2) * 10
            } else if word == "hundred" {
                current = max(current, 1) * 100
            } else if word == "thousand" || word == "million" {
                total += max(current, 1) * (word == "thousand" ? 1_000 : 1_000_000)
                current = 0
            }
        }
        return Double(total + current)
    }
}
