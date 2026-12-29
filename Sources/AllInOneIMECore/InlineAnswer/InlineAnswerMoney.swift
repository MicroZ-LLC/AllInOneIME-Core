import Foundation

extension InlineAnswerLine {
    private static let scales: [Character: Double] = ["万": 1e4, "萬": 1e4, "亿": 1e8, "億": 1e8]
    private static let yuan = ["元", "块", "块钱", "塊", "塊錢"]
    private static let beforeAWeekday = ["周", "週", "礼拜", "禮拜", "星期"]
    private static let beforeOne: Set<Character> = Set("统統唯之单單专專同另某每")
    private static let beforeAnyNumber: Set<Character> = Set("双雙")
    private static let minusWords: Set<Character> = Set("负負−")
    private static let minusSigns: Set<Character> = Set("-－−–")
    private static let betweenGroups: Set<Character> = Set(",，'’‘＇`´٬")
    private static let ranges = ["到", "至", "~", "～", "-", "–", "—", "to", "and", "or", "或"]
    private static let conditions = ["满", "滿", "买", "買", "过", "過", "够", "夠", "充", "消费", "消費"]
    private static let saleDays: Set<String> = ["十一", "618", "6.18", "11.11", "12.12"]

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
        guard let value = takeNumber(), isWholeAmount(characters[self.end..<end]) else {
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
        let start = end
        guard let price = takeAmountMaybeInYuan() else { return nil }
        let written = characters[end..<start].filter { !$0.isWhitespace }
        var before = self
        before.skipSpaces()
        return Self.saleDays.contains(String(written)) || before.take(longestOf: Self.conditions) != nil ? nil : price
    }

    func isWholeAmount(_ number: ArraySlice<Character>) -> Bool {
        var before = self
        before.skipSpaces()
        if before.take("¥") || before.take("￥") {
            guard before.last.map(Self.joinsNumber.contains) != true else { return false }
        } else {
            before = self
        }
        return !before.isPartOfAWord(number) && !before.follows(Self.minusWords) && !before.endsARange
            && !isTheLastGroup(number) && !isTheDecimals
    }

    var isNegative: Bool {
        var before = self
        before.skipSpaces()
        _ = before.take("¥") || before.take("￥")
        return before.follows(Self.minusSigns)
    }

    private func follows(_ characters: Set<Character>) -> Bool {
        var before = self
        before.skipSpaces()
        return before.last.map(characters.contains) == true
    }

    private func isPartOfAWord(_ number: ArraySlice<Character>) -> Bool {
        guard let last, let first = number.first else { return false }
        if Self.beforeAnyNumber.contains(last) || last == "上" && first == "百" { return true }
        guard number.count == 1, Self.chineseNumerals.contains(first) else { return false }
        var line = self
        return first == "一" && Self.beforeOne.contains(last) || line.take(longestOf: Self.beforeAWeekday) != nil
    }

    private func isTheLastGroup(_ number: ArraySlice<Character>) -> Bool {
        guard number.prefix(while: { $0.isASCII && $0.isNumber }).count == 3 else { return false }
        var line = self
        while let last = line.last, last.isWhitespace || Self.betweenGroups.contains(last) { _ = line.take(last) }
        guard line.end < end else { return false }
        if let last = line.last, last.isNumber, !last.isASCII, !Self.chineseNumerals.contains(last) { return true }
        guard line.takeDigits(1...3) != nil else { return false }
        guard let mark = line.last, !mark.isWhitespace, !mark.isWide, !"¥￥$€£".contains(mark), !Self.betweenGroups.contains(mark)
        else { return true }
        guard !mark.isLetter, !mark.isNumber, !"#@_".contains(mark), line.take(mark) else { return false }
        return line.last?.isNumber != true
    }

    private var isTheDecimals: Bool {
        var line = self
        line.skipSpaces()
        guard let mark = line.last, ".．。｡﹒·・٫".contains(mark), line.take(mark) else { return false }
        line.skipSpaces()
        return line.last.map { $0.isNumber && !Self.chineseNumerals.contains($0) } ?? false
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
    static func exact(_ value: Double) -> Decimal { Decimal(string: String(format: "%.15g", value)) ?? Decimal(value) }

    static func twoDecimals(_ value: Decimal) -> Decimal {
        var (value, rounded) = (value, Decimal())
        NSDecimalRound(&rounded, &value, 2, .plain)
        return rounded
    }
}
