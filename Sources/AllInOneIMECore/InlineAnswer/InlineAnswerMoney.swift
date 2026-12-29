import Foundation

extension InlineAnswerLine {
    private static let scales: [Character: Double] = ["万": 1e4, "萬": 1e4, "亿": 1e8, "億": 1e8]
    private static let yuan = ["元", "块", "块钱", "塊", "塊錢"]
    private static let beforeOneDigit: Set<Character> = Set("周週期拜统統唯之单單专專同另某")
    private static let beforeAnyNumber: Set<Character> = Set("双雙负負")
    private static let ranges = ["到", "至", "~", "～", "-", "–", "—"]
    private static let conditions: Set<Character> = Set("满滿买買")

    mutating func takeAmount() -> Double? {
        let start = self
        skipSpaces()
        var scale = 1.0
        if let named = last, let typed = Self.scales[named] {
            _ = take(named)
            skipSpaces()
            scale = typed
        }
        let end = end
        guard let value = takeNumber(), !isPartOfAWord(characters[self.end..<end]), !endsARange else {
            self = start
            return nil
        }
        return value * scale
    }

    mutating func takeAmountMaybeInYuan() -> Double? {
        skipSpaces()
        _ = take(longestOf: Self.yuan)
        return takeAmount()
    }

    mutating func takePrice() -> Double? {
        guard let price = takeAmountMaybeInYuan(), last.map(Self.conditions.contains) != true else { return nil }
        return price
    }

    var followsANumber: Bool {
        var line = self
        return line.skipSpaces() && line.last?.isNumber == true
    }

    private func isPartOfAWord(_ number: ArraySlice<Character>) -> Bool {
        guard let last, let first = number.first else { return false }
        if Self.beforeAnyNumber.contains(last) { return true }
        return Self.chineseNumerals.contains(first) && number.count == 1 && Self.beforeOneDigit.contains(last)
            || last == "上" && "十百".contains(first)
    }

    private var endsARange: Bool {
        var line = self
        line.skipSpaces()
        guard line.take(longestOf: Self.ranges) != nil else { return false }
        line.skipSpaces()
        return line.last.map { $0.isNumber || Self.chineseNumerals.contains($0) } ?? false
    }
}

extension InlineAnswer {
    static func twoDecimals(_ value: Double) -> String { Arithmetic.format((value * 100 + 1e-7).rounded() / 100) }
}
