import Foundation

struct InlineAnswerLine: Sendable {
    let characters: [Character]
    let startsLine: Bool
    private(set) var end: Int

    static let chineseNumerals: Set<Character> = Set("零〇一二两兩三四五六七八九十百千万萬点點")
    private static let ordinals: Set<Character> = Set("第几幾数數")
    static let joinsNumber: Set<Character> = Set("+-－−–/.'$€£¥￥#_@&=^*×÷%\\")
    static let longestNumber = 12

    init(_ line: some StringProtocol, startsLine: Bool = true) {
        characters = Array(line)
        self.startsLine = startsLine
        end = characters.count
    }

    var last: Character? { end > 0 ? characters[end - 1] : nil }
    var length: Int { characters.count - end }
    var rest: String { String(characters[..<end]) }

    @discardableResult
    mutating func skipSpaces() -> Bool {
        let before = end
        while let last, last.isWhitespace { end -= 1 }
        return end < before
    }

    mutating func take(_ character: Character) -> Bool {
        guard last == character else { return false }
        end -= 1
        return true
    }

    mutating func take(longestOf words: some Sequence<String>, exactly: Bool = false) -> String? {
        var longest: String?
        for word in words where word.count > longest?.count ?? 0 && word.count <= end {
            let typed = String(characters[(end - word.count)..<end])
            if (exactly ? typed : typed.lowercased()) == word { longest = word }
        }
        end -= longest?.count ?? 0
        return longest
    }

    mutating func take(last count: Int) -> String? {
        guard count <= end else { return nil }
        defer { end -= count }
        return String(characters[(end - count)..<end])
    }

    mutating func takeDigits(_ count: ClosedRange<Int>) -> Int? {
        let digits = characters[..<end].reversed().prefix { $0.isASCII && $0.isNumber }.count
        guard count.contains(digits) else { return nil }
        defer { end -= digits }
        return Int(String(characters[(end - digits)..<end]))
    }

    mutating func takeNumber(longest: Int = longestNumber, after signs: Set<Character> = []) -> Double? {
        guard let last else { return nil }
        let isArabic = last.isASCII && last.isNumber
        guard isArabic || Self.chineseNumerals.contains(last) else { return nil }
        var written = Array(
            characters[..<end].reversed().prefix {
                isArabic ? $0.isASCII && $0.isNumber || $0 == "." || $0 == "," : Self.chineseNumerals.contains($0)
            }.reversed())
        if written.first == "," { written.removeFirst() }
        guard written.count <= longest, let value = isArabic ? Self.arabic(written) : Self.chinese(written) else { return nil }
        end -= written.count
        return startsNumber || self.last.map(signs.contains) == true ? value : nil
    }

    mutating func takeWhole(_ range: ClosedRange<Int>) -> Int? {
        guard let value = takeNumber(), value == value.rounded(), let whole = Int(exactly: value), range.contains(whole) else { return nil }
        return whole
    }

    var startsWord: Bool {
        guard let last else { return true }
        return !(last.isNumber || last == "-" || last == "_" || last.isLetter && !last.isWide)
    }

    private var startsNumber: Bool {
        guard let last else { return startsLine }
        if last.isNumber || last.isLetter && !last.isWide { return false }
        if last == ":", end > 1, characters[end - 2].isNumber { return false }
        return !Self.joinsNumber.contains(last) && !Self.chineseNumerals.contains(last) && !Self.ordinals.contains(last)
    }

    private static func arabic(_ written: [Character]) -> Double? {
        let parts = String(written).split(separator: ".", omittingEmptySubsequences: false)
        guard let whole = parts.first, parts.count <= 2, !whole.isEmpty, parts.last?.isEmpty == false,
            parts.dropFirst().allSatisfy({ !$0.contains(",") })
        else { return nil }
        let groups = whole.split(separator: ",", omittingEmptySubsequences: false)
        if groups.count > 1 {
            guard let first = groups.first, (1...3).contains(first.count), groups.dropFirst().allSatisfy({ $0.count == 3 }) else {
                return nil
            }
        }
        return Double(String(written).replacingOccurrences(of: ",", with: ""))
    }

    private static func chinese(_ written: [Character]) -> Double? {
        let digits = Set("一二两兩三四五六七八九"), points = Set("点點")
        guard let first = written.first, !points.contains(first), !written.contains(where: { "万萬千".contains($0) }) else { return nil }
        let point = written.firstIndex(where: points.contains) ?? written.count
        let saysARange = zip(written[..<point], written[..<point].dropFirst()).contains { digits.contains($0) && digits.contains($1) }
        guard !saysARange else { return nil }
        return RewriteNumbers.chineseValue(String(written).replacingOccurrences(of: "點", with: "点"))
    }
}
