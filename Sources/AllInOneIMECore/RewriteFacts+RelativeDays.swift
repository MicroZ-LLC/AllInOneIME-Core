import Foundation

enum RewriteRelativeDays {
    static let chinese = rewritePattern(
        "大前天|大[后後]天|(?<![之以目当當提面眼从從])前天(?![气氣天])"
            + "|(?<![然之以最今事此随隨])[后後]天(?![气氣性天])|昨[天日晚早]"
            + "|(?<![如当當至现現])今[天日儿兒晚早晨]|(?<![明说說证證表分聪聰发發文声聲照光透鲜鮮简簡清])明[天日儿兒晚早晨]")
    static let english = rewritePattern(
        "\\b(?:(?:the\\s+)?day\\s+after\\s+tomorrow|(?:the\\s+)?day\\s+before\\s+yesterday"
            + "|(?:tomorrow|yesterday)(?:\\s+(?:morning|afternoon|evening|night))?|tom+or+ow|tmrw|tmr|2morrow|2moro|2nite|2day|tonight|today|last\\s+night"
            + "|this\\s+(?:morning|afternoon|evening))\\b", ignoringCase: true)

    static func meaning(chinese written: String) -> RewriteValue.Meaning {
        let offsets: [Character: Int] = ["前": -2, "昨": -1, "今": 0, "明": 1, "后": 2, "後": 2]
        let day = written.hasPrefix("大") ? (written.contains("前") ? -3 : 3) : written.first.flatMap { offsets[$0] } ?? 0
        let last = written.last
        let evening: Bool? = last == "晚" ? true : last == "早" || last == "晨" ? false : nil
        return .relativeDay(day, evening: evening)
    }

    static func meaning(english written: String) -> RewriteValue.Meaning {
        let words = written.lowercased()
        let day: Int
        if words.contains("after") {
            day = 2
        } else if words.contains("before") {
            day = -2
        } else if words.contains("yesterday") || words.hasPrefix("last") {
            day = -1
        } else {
            day = ["tom", "tm", "2mo"].contains { words.hasPrefix($0) } ? 1 : 0
        }
        let evening: Bool? =
            words.hasSuffix("night") || words.hasSuffix("nite") || words.hasSuffix("evening") || words.hasSuffix("afternoon")
            ? true
            : words.hasSuffix("morning") ? false : nil
        return .relativeDay(day, evening: evening)
    }
}
