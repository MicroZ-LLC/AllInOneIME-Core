import Foundation

extension SpokenTimes {
    private static let interval = ReminderPattern(
        "(?:(?<![0-9])(?<n>[0-9]{1,2}|[一二三四五六七八九十]{1,2}|한|두|세|네|다섯|여섯)\\s*(?<unit>日|週|[かカヶケヵ箇個]月|年|일|주|개월|달|년)[간間일]?|(?<name>하루|이틀|사흘|나흘))"
            + "\\s*(?<suffix>ごと|おき|마다)",
        groups: ["n", "unit", "name", "suffix"])
    private static let intervalUnits: [(unit: String, step: DateComponents)] = [
        ("月|월|달", DateComponents(month: 1)), ("年|년|해", DateComponents(year: 1)), ("週|曜|주|요일", DateComponents(day: 7)),
    ]

    func step(of source: String) -> DateComponents {
        if let found = Self.interval.all(in: source).first, let count = (found["n"] ?? found["name"]).flatMap(number), count > 0 {
            let unit = found["unit"] ?? "日", skipsDays = unit == "日" && found["suffix"] == "おき"
            return Self.step(unit, times: skipsDays ? count + 1 : count)
        }
        for (word, times) in [("[隔격]", 2), ("[毎매]", 1)] {
            guard let range = source.range(of: word + "[日週月年일주월달년]", options: .regularExpression) else { continue }
            return Self.step(String(source[range].suffix(1)), times: times)
        }
        let every = "(?:[週月年]|曜日?|週末|주말|주|달|월|년|해|요일)(?=ごと|おき|마다)"
        return Self.step(source.range(of: every, options: .regularExpression).map { String(source[$0]) } ?? "日", times: 1)
    }

    private static func step(_ unit: String, times: Int) -> DateComponents {
        let step = intervalUnits.first { unit.range(of: $0.unit, options: .regularExpression) != nil }?.step ?? DateComponents(day: 1)
        return DateComponents(year: step.year.map { $0 * times }, month: step.month.map { $0 * times }, day: step.day.map { $0 * times })
    }

    func weekdays(in text: String) -> Set<Int> {
        let names = text.replacingOccurrences(of: "曜日|요일", with: " ", options: .regularExpression)
        let days = names.compactMap(weekdays.firstIndex)
        guard days.count == 2, names.range(of: Self.through, options: .regularExpression) != nil else { return Set(days) }
        return Set((0...(days[1] - days[0] + 7) % 7).map { (days[0] + $0) % 7 })
    }

    private static let through = "[〜～~\\-–]|から|부터"

    func places(in text: String) -> [Int] {
        let words: [Character: Int] = ["最": -1, "마": -1, "첫": 1, "둘": 2, "셋": 3, "넷": 4, "다": 5]
        return text.compactMap { words[$0] ?? ReminderParser.chineseNumber(String($0)) ?? Int(String($0)) }
    }

    static let years = ["今年": 0, "来年": 1, "再来年": 2, "올해": 0, "내년": 1, "내후년": 2]

    static let lastDay = -1

    func daysOfMonth(_ found: ReminderPattern.Found) -> [Int]? {
        if found["last"] != nil { return [Self.lastDay] }
        if let only = found["only"] { return number(only).map { [$0] } }
        return found["monthdays"].map { text in
            text.split { !$0.isNumber && !"〇一二三四五六七八九十末말".contains($0) }
                .compactMap { "末말".contains($0) ? Self.lastDay : number(String($0)) }
        }
    }

    static let repeatingDayGroups = ["list", "workdays", "last", "monthdays", "nth", "nthday"]

    static let japaneseRepeatingDays: String = {
        let day = "[月火水木金土日]", every = "(?<=(?:毎週|隔週|週ごと)の?\\s{0,2})", month = "(?<=(?:毎月|隔月)の?\\s{0,2})"
        let number = "(?:[0-9]{1,2}|[一二三四五六七八九十]{1,3})"
        let part = "午前|午後|正午|早朝|朝|昼|夕方|夜|晩|深夜"
        return every
            + "(?<list>\(day)(?:曜日?)?\\s*(?:\(through))\\s*\(day)(?:曜日?|(?=\(part)|\\P{Han}|$))|\(day)曜日?(?:\\s*[,、・/と]\\s*\(day)(?:曜日?)?)*|\(day)(?:[\\s,、・/と]*\(day))+(?:曜日?)?(?=\(part)|\\P{Han}|$)"
            + "|\(day)(?=[のに]?\\s*(?:\(part)|[0-9]{1,2}(?:時|:))|に|$))"
            + "|(?<workdays>平日)(?=ごと|[はに]?\\s*毎[日朝晩夕])"
            + "|" + month + "(?<monthdays>(?:\(number)\\s*日?\\s*[,、・/と]\\s*)+(?:\(number)\\s*日(?![間目])|末日?))"
            + "|" + month + "(?<last>末日?)"
            + "|" + month + "(?<nth>第\\s*[1-5一二三四五](?:\\s*[,、・/と]\\s*(?:第?\\s*[1-5一二三四五]|最終))*|最終)(?:週の?)?\\s*(?<nthday>\(day)(?=曜))曜日?"
    }()

    static func koreanRepeatingDays(parts: String, native: String) -> String {
        let day = "[월화수목금토일]", every = "(?<=(?:매주|격주|주마다)\\s{0,2})", month = "(?<=(?:매달|매월|격월|달마다)\\s{0,2})"
        return every
            + "(?<list>\(day)(?:요일)?\\s*(?:\(through))\\s*\(day)(?:요일)?|\(day)요일(?:\\s*(?:[,·・/]|와|과|하고)\\s*\(day)(?:요일)?)*|\(day)(?:[\\s,·・/]*\(day))+(?:요일)?"
            + "|\(day)(?=\\s*(?:\(parts)|[0-9]{1,2}(?:시|:)|(?:\(native))\\s*시)|에|마다|$))"
            + "|(?<![가-힣])(?<workdays>평일)(?=마다|에?\\s*매일)"
            + "|" + month + "(?<monthdays>(?:[0-9]{1,2}\\s*일?\\s*(?:[,·・/]|와|과|하고)\\s*)+(?:[0-9]{1,2}\\s*일(?!간|차|째)|말일?))"
            + "|" + month + "(?<last>말일?)"
            + "|" + month + "(?<nth>(?:첫|둘|셋|넷|다섯)째?(?:\\s*[,·・/와과]?\\s*(?:(?:둘|셋|넷|다섯)째|마지막))*|마지막)\\s*(?:주\\s*)?(?<nthday>\(day))요일"
    }

    static func koreanRepeats(word: String, parts: String, native: String) -> ReminderPattern {
        let count = "(?:[0-9]|\(native)|[일이삼사오육칠팔구십])\\s*"
        let times =
            "\(count)(?:일|시|주|달|년)|시간|시\\s*반|"
            + "(?:[0-9]|십|(?<=시)\\s*[일이삼사오육칠팔구십]+)\\s*분|요일|주일|주말|개월|\(word)(?:주|달|월|해|날|평일|휴일|공휴일|하루|이틀|사흘|나흘|아침|점심|저녁|밤|새벽|낮|분기)|때"
        return ReminderPattern(
            "\(word)(?:매(?:주|일|달|월|년)|격(?:주|일|월))(?=[\\s0-9]|$|로|[월화수목금토일]요일|\(parts))|(?:\(times))마다(?=[^가-힣]|는|$)", groups: [])
    }
}

extension ReminderPattern.Found {
    var namesARepeat: Bool { SpokenTimes.repeatingDayGroups.contains { groups[$0] != nil } }
}
