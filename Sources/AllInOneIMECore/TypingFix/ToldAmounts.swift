import Foundation

struct ToldAmounts {
    private struct Amount {
        var value: Double?
        var before: String
        var after: String
    }

    private var amounts: [Amount]
    private var words: [Double]
    private var text: String

    init(_ line: String) {
        text = line.lowercased()
        let numbers = ToldNumbers(text)
        amounts = numbers.all.map { number in
            let after = String(numbers.characters[number.range.upperBound...].drop(while: \.isWhitespace))
            let before = String(numbers.characters[..<number.range.lowerBound]).trimmingCharacters(in: .whitespaces)
            return Amount(value: number.value.flatMap { Self.scaled($0, after) }, before: before, after: after)
        }
        words = text.split { !$0.isLetter || $0.isWide }.compactMap { Self.spelledOut[String($0)] }
        words += Self.together.filter { text.contains($0.key) }.map(\.value)
    }

    var areCounted: Bool {
        guard !amounts.contains(where: Self.isADate) else { return false }
        return (Self.money + Self.rates).contains(where: text.contains) || !amounts.contains(where: Self.isADuration)
    }

    func hold(_ asked: String) -> Bool {
        guard !amounts.contains(where: { $0.value == nil }) else { return false }
        let used = ToldNumbers(asked).all.map(\.value)
        let saysOne = text.contains("一") || text.split { !$0.isLetter }.contains("one") || amounts.contains { Self.forms($0).count > 1 }
        let isYearly = ["年", "year", "annual"].contains(where: text.contains)
        let mayBeUsed = amounts.flatMap(Self.forms) + words + (isYearly ? [12] : []) + (saysOne ? [1] : [])
        return !used.isEmpty && used.allSatisfy { value in value.map { Self.isAmong(mayBeUsed, $0) } ?? false }
            && amounts.allSatisfy { amount in Self.forms(amount).contains { Self.isAmong(used.compactMap(\.self), $0) } }
    }

    private static func isAmong(_ values: [Double], _ value: Double) -> Bool {
        values.contains { abs($0 - value) <= 1e-9 * max(1, abs(value)) }
    }

    private static func forms(_ amount: Amount) -> [Double] {
        guard let value = amount.value else { return [] }
        if amount.after.hasPrefix("折") {
            let left = value / (value >= 10 ? 100 : 10)
            return [value, left, 1 - left]
        }
        let isAShare = ["%", "％", "percent", "个点", "個點"].contains(where: amount.after.hasPrefix) || amount.before.hasSuffix("百分之")
        return isAShare ? [value, value / 100, 1 + value / 100, 1 - value / 100, 100 + value, 100 - value] : [value]
    }

    private static func scaled(_ value: Double, _ after: String) -> Double? {
        let word = String(after.prefix { $0.isLetter && !$0.isWide })
        if ["m", "b"].contains(word) { return nil }
        if let scale = scales[word] { return value * scale }
        return after.first.flatMap { wideScales[$0] }.map { value * $0 } ?? value
    }

    private static func isADate(_ amount: Amount) -> Bool {
        if ["周", "週", "星期", "礼拜", "禮拜", "第", "初", ":", "："].contains(where: amount.before.hasSuffix) { return true }
        if amount.before.last.map({ "/-".contains($0) }) == true, amount.before.dropLast().last?.isNumber == true { return true }
        if amount.before.split(whereSeparator: { !$0.isLetter }).last.map({ months.contains(String($0.prefix(3))) && $0.count != 4 })
            == true,
            amount.before.last?.isLetter == true
        {
            return true
        }
        let word = String(amount.after.prefix { $0.isLetter && !$0.isWide || $0 == "'" })
        return ["号", "號", "日", "点", "點", "月", "时", "時", ":", "a.m", "p.m"].contains(where: amount.after.hasPrefix)
            || ["am", "pm", "o'clock", "st", "nd", "rd", "th"].contains(word)
    }

    private static func isADuration(_ amount: Amount) -> Bool {
        let after = amount.after.drop { "个個".contains($0) }
        return ["天", "小时", "小時", "钟头", "鐘頭", "分钟", "分鐘", "秒", "周", "週", "星期", "礼拜", "禮拜", "月", "年", "晚", "夜"].contains(
            where: after.hasPrefix)
            || ["day", "hour", "hr", "min", "second", "sec", "week", "month", "year", "night"].contains(
                where: after.drop { $0 == "-" }.hasPrefix)
    }

    private static let months: Set = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let money = [
        "$", "¥", "￥", "€", "£", "元", "块", "塊", "钱", "錢", "工资", "工資", "薪", "租", "价", "價", "费", "費", "美金", "刀", "rent", "salary", "price",
        "cost", "pay",
        "paid", "bill", "fee", "bucks", "dollar",
    ]
    private static let rates = [
        "每天", "每日", "每周", "每週", "每月", "每年", "a day", "per day", "every day", "daily", "a week", "per week", "every week",
    ]
    private static let scales: [String: Double] = [
        "k": 1000, "w": 10000, "grand": 1000, "hundred": 100, "thousand": 1000, "million": 1_000_000, "billion": 1_000_000_000,
    ]
    private static let wideScales: [Character: Double] = [
        "百": 100, "千": 1000, "仟": 1000, "万": 10000, "萬": 10000, "亿": 100_000_000, "億": 100_000_000,
    ]
    private static let together: [String: Double] = ["俩": 2, "倆": 2, "仨": 3, "一半": 2, "对半": 2, "對半": 2]
    private static let spelledOut: [String: Double] = [
        "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "dozen": 12, "twenty": 20, "both": 2, "couple": 2, "half": 2, "twice": 2, "double": 2,
    ]
}
