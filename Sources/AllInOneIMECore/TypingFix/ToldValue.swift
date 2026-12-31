import Foundation

struct ToldValue {
    var asked: String
    var line: String
    var ownCurrency: String?

    var isInChinese: Bool { Autocomplete.languageText(line).contains(where: \.isWideLetter) }

    var form: String {
        ["mail": "my email is", "link": "link:"][asked] ?? (isInChinese ? "是 " : "is ") + asked
    }

    func text(_ answer: InlineAnswer.Answer) -> String? {
        let bare = Self.bare(answer)
        switch answer.kind {
        case .mail: return MailOwner.isTheUser(in: line) ? bare : nil
        case .link: return bare
        case .sum: return Self.isAShare(asked, in: line) || line.last?.isNumber == true ? nil : Self.rounded(bare)
        case .currency: return ToldMoney(line: line, ownCurrency: ownCurrency).holds(asked) ? behindASign(bare) : nil
        case .unit: return ToldMeasure(line: line).holds(bare) ? bare : nil
        case .date, .timeZone, .duration, .timestamp, .portion, .capitals: return nil
        }
    }

    func joint(_ kind: InlineAnswer.Kind) -> String {
        guard let last = line.last, !last.isWhitespace, !Self.signs.contains(last) else { return "" }
        let isPersonal = Self.isPersonal(kind)
        if last.isWideLetter { return isPersonal ? ("是到為为給给".contains(last) ? "" : "：") : "" }
        return last.isWide || "=(（\"“".contains(last) ? "" : " "
    }

    static func bare(_ answer: InlineAnswer.Answer) -> String {
        answer.text.trimmingCharacters(in: isPersonal(answer.kind) ? CharacterSet(charactersIn: " ：") : aroundAValue)
    }

    static func isPersonal(_ kind: InlineAnswer.Kind) -> Bool { kind == .mail || kind == .link }

    static func rounded(_ sum: String) -> String {
        guard let value = Double(sum), (value * 100).isFinite else { return sum }
        return abs(value) < 0.1 ? InlineAnswer.threeDigits(value) : Arithmetic.format((value * 100).rounded() / 100)
    }

    private static let signs: Set<Character> = Set("$¥￥€£")
    private static let aroundAValue = CharacterSet(charactersIn: " =：:（）()约約")
    private static let shares = [
        "百分", "同比", "环比", "環比", "涨", "漲", "增", "跌", "降", "提高", "提升", "上升", "减少", "減少", "比例", "占", "佔", "率", "percent", "grew", "growth",
        "increase", "decrease", "conversion", "ratio", "share",
    ]

    private static func isAShare(_ sum: String, in line: String) -> Bool {
        let text = ["汇率", "匯率", "share of", "shared"].reduce(line.lowercased()) { $0.replacingOccurrences(of: $1, with: "") }
        return sum.contains("/") && shares.contains(where: text.contains)
    }

    private func behindASign(_ amount: String) -> String {
        guard line.last.map(Self.signs.contains) == true, let first = amount.firstIndex(where: \.isNumber),
            let last = amount.lastIndex(where: \.isNumber)
        else { return amount }
        return String(amount[first...last])
    }
}
