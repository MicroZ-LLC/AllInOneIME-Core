import Foundation

extension InlineAnswer {
    static let capitals = Finder(kind: .capitals) { typed, _ in
        var line = typed
        guard line.take("：") || line.take(":"), let asked = line.take(longestOf: ["大写", "大寫"]) else { return [] }
        while let last = line.last, last.isWhitespace || "，,、（(。；;元整".contains(last) { _ = line.take(last) }
        guard let cents = line.takeCents() else { return [] }
        let text = inCapitals(cents, asked == "大寫" ? .traditional : .simplified)
        return [Match(length: line.length) { _ in text }]
    }

    private static func inCapitals(_ cents: Int, _ wording: Wording) -> String {
        let digits = Array(wording == .traditional ? "零壹貳參肆伍陸柒捌玖" : "零壹贰叁肆伍陆柒捌玖").map(String.init)
        let big = wording == .traditional ? ["", "萬", "億"] : ["", "万", "亿"]
        let whole = cents / 100, tenths = cents / 10 % 10, last = cents % 10
        var text = "", skipped = false, groupHasDigits = false
        for place in stride(from: String(whole).count - 1, through: 0, by: -1) where whole > 0 {
            let digit = String(whole).reversed().map { $0.wholeNumberValue ?? 0 }[place]
            if digit == 0 {
                skipped = true
            } else {
                text += (skipped ? digits[0] : "") + digits[digit] + ["", "拾", "佰", "仟"][place % 4]
                (skipped, groupHasDigits) = (false, true)
            }
            if place % 4 == 0 {
                if groupHasDigits { text += big[place / 4] }
                groupHasDigits = false
            }
        }
        if whole > 0 { text += "元" }
        guard tenths > 0 || last > 0 else { return text + "整" }
        if tenths > 0 { text += digits[tenths] + "角" } else if whole > 0 { text += digits[0] }
        return last > 0 ? text + digits[last] + "分" : text
    }
}

extension InlineAnswerLine {
    fileprivate mutating func takeCents() -> Int? {
        let start = end
        guard let value = takeNumber(longest: "999,999,999,999.99".count, after: ["¥", "￥"]), isWholeAmount(characters[end..<start]),
            !isNegative
        else { return nil }
        let decimals = characters[end..<start].drop { !".点點".contains($0) }.dropFirst().count
        guard decimals <= 2, value > 0, value < 1e12 else { return nil }
        let cents = Int((value * 100).rounded())
        return cents > 0 ? cents : nil
    }
}
