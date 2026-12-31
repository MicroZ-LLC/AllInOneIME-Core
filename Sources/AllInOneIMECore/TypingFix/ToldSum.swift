import Foundation

struct ToldSum {
    var line: String

    func holds(_ asked: String, _ result: String) -> Bool {
        let told = ToldAmounts(line)
        guard line.last?.isNumber != true, !ToldMoney.namesTwoCurrencies(line), told.areCounted, told.hold(asked) else { return false }
        guard asked.contains("/") else { return true }
        let text = ["汇率", "匯率"].reduce(line.lowercased()) { $0.replacingOccurrences(of: $1, with: "rate") }
        guard !Self.shares.contains(where: text.contains) else { return false }
        return abs(Double(result) ?? 0) >= 1 || Self.splits.contains(where: text.contains)
    }

    private static let shares = [
        "百分", "同比", "环比", "環比", "涨", "漲", "增", "跌", "降", "提高", "提升", "上升", "减少", "減少", "比例", "占", "佔", "率", "percent", "grew", "growth",
        "increase", "decrease", "conversion", "ratio",
    ]
    private static let splits = ["分", "每", "摊", "攤", "一个", "一個", "一人", "each", "per ", "split", "share", "rate"]
}
