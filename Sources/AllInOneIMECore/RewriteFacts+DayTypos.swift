import Foundation

enum RewriteDayTypos {
    static let pattern = rewritePattern("(?<![A-Za-z])[A-Za-z]{2,}day(?![A-Za-z])", ignoringCase: true)
    private static let days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let slips = 2

    static func meaning(_ written: String) -> RewriteValue.Meaning? {
        let word = written.lowercased()
        guard !days.contains(word), !RedactionWords.isEnglish(word) else { return nil }
        let distances = days.map { distance(word, $0) }
        guard let best = distances.min(), best <= slips, distances.filter({ $0 == best }).count == 1,
            let index = distances.firstIndex(of: best),
            let day = ReminderParser.weekdayIndex(Substring(days[index]))
        else { return nil }
        return .weekday(day, week: nil)
    }

    private static func distance(_ first: String, _ second: String) -> Int {
        let first = Array(first), second = Array(second)
        var rows = [Array(0...second.count)]
        for row in 1...max(first.count, 1) where !first.isEmpty {
            var current = [row] + Array(repeating: 0, count: second.count)
            for column in 1...second.count {
                let same = first[row - 1] == second[column - 1]
                current[column] = min(rows[row - 1][column] + 1, current[column - 1] + 1, rows[row - 1][column - 1] + (same ? 0 : 1))
                if row > 1, column > 1, first[row - 1] == second[column - 2], first[row - 2] == second[column - 1] {
                    current[column] = min(current[column], rows[row - 2][column - 2] + 1)
                }
            }
            rows.append(current)
        }
        return rows[first.count][second.count]
    }
}
