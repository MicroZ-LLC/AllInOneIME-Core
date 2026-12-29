import Foundation

extension InlineAnswerLine {
    private static let scales: [Character: Double] = ["万": 1e4, "萬": 1e4, "亿": 1e8, "億": 1e8]
    private static let yuan = ["元", "块", "块钱", "塊", "塊錢"]

    mutating func takeAmount() -> Double? {
        let start = self
        skipSpaces()
        guard let named = last, let scale = Self.scales[named] else { return takeNumber() }
        _ = take(named)
        skipSpaces()
        guard let value = takeNumber() else {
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
}

extension InlineAnswer {
    static func twoDecimals(_ value: Double) -> String { Arithmetic.format((value * 100).rounded() / 100) }
}
