import Foundation

extension SpokenTimes {
    private static let interval = ReminderPattern(
        "(?:(?<![0-9])(?<n>[0-9]{1,2}|[一二三四五六七八九十]{1,2}|한|두|세|네|다섯|여섯)\\s*(?<unit>日|週|[かカヶケヵ箇個]月|年|일|주|개월|달|년)[간間일]?|(?<name>하루|이틀|사흘|나흘))"
            + "\\s*(?<suffix>ごと|おき|마다)",
        groups: ["n", "unit", "name", "suffix"])
    private static let intervalUnits: [(unit: String, step: DateComponents)] = [
        ("月|월|달", DateComponents(month: 1)), ("年|년", DateComponents(year: 1)), ("週|曜|주|요일", DateComponents(day: 7)),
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
        let every = "(?:[週月年]|曜日?|주|달|월|년|요일)(?=ごと|おき|마다)"
        return Self.step(source.range(of: every, options: .regularExpression).map { String(source[$0]) } ?? "日", times: 1)
    }

    private static func step(_ unit: String, times: Int) -> DateComponents {
        let step = intervalUnits.first { unit.range(of: $0.unit, options: .regularExpression) != nil }?.step ?? DateComponents(day: 1)
        return DateComponents(year: step.year.map { $0 * times }, month: step.month.map { $0 * times }, day: step.day.map { $0 * times })
    }
}
