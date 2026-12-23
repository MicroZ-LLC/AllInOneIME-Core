import Foundation

enum RewriteOneOClock {
    private static let dayBefore = rewritePattern("(?:[今明昨后後][天日]|(?:周|週|星期|礼拜|禮拜)[一二三四五六日天]|[0-9一二三四五六七八九十][日号號])\\s*$")
    private static let openingBefore = rewritePattern("(?:^|[\\s\\p{P}]|在|到|于|於|从|從)$")
    private static let clockAfter = rewritePattern("^(?:钟|鐘|整)")
    private static let eventAfter = rewritePattern("^(?:开|開|见|見|到|出|集|前|后|後|左右)")
    private static let degreeAfter = rewritePattern("^\\s?(?:都|也|点|點|儿|兒)")

    static func isUnclear(_ range: Range<Int>, _ text: RewriteText) -> Bool {
        let written = String(text.masked[range])
        guard written == "一点" || written == "一點" else { return false }
        let before = String(text.masked[..<range.lowerBound].suffix(6))
        let after = String(text.masked[range.upperBound...].prefix(4))
        if isFound(degreeAfter, in: after) { return true }
        if isFound(clockAfter, in: after) || isFound(dayBefore, in: before) { return false }
        return !(isFound(openingBefore, in: before) && isFound(eventAfter, in: after))
    }

    private static func isFound(_ pattern: NSRegularExpression?, in text: String) -> Bool {
        pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
