import Foundation

struct ToldValue {
    var asked: String
    var line: String
    var now: Date
    var ownZone: TimeZone

    func mayAnswer(_ kind: InlineAnswer.Kind) -> Bool {
        switch kind {
        case .date: return lengths(in: Self.days).contains { asked.hasPrefix("in \($0.count) ") && asked.contains($0.unit) }
        case .duration: return lengths(in: Self.minutesAndHours).isEmpty && !leavesOutTheHalfDay
        case .timeZone: return namesNoOtherZone
        default: return true
        }
    }

    var inSeason: String {
        guard let named = asked.split(separator: " ").last.map(String.init), !line.contains(named),
            let season = Self.seasons.first(where: { $0.names.contains(named) }), let zone = TimeZone(identifier: season.city)
        else { return asked }
        return asked.dropLast(named.count) + season.names[zone.isDaylightSavingTime(for: now) ? 1 : 0]
    }

    static func rounded(_ sum: String) -> String {
        guard let value = Double(sum), abs(value) >= 1 else { return sum }
        return Arithmetic.format((value * 100).rounded() / 100)
    }

    private static let seasons: [(names: [String], city: String)] = [
        (["PST", "PDT"], "America/Los_Angeles"), (["MST", "MDT"], "America/Denver"), (["EST", "EDT"], "America/New_York"),
        (["GMT", "BST"], "Europe/London"), (["CET", "CEST"], "Europe/Berlin"), (["AEST", "AEDT"], "Australia/Sydney"),
    ]

    private static let days = [
        "天": "day", "日": "day", "day": "day", "days": "day", "周": "week", "週": "week", "星期": "week", "礼拜": "week", "禮拜": "week",
        "个星期": "week", "個星期": "week", "个礼拜": "week", "個禮拜": "week", "week": "week", "weeks": "week",
    ]
    private static let minutesAndHours = [
        "分钟", "分鐘", "小时", "小時", "个小时", "個小時", "min", "mins", "minute", "minutes", "hour", "hours",
    ].reduce(into: [String: String]()) { $0[$1] = $1 }
    private static let englishCounts = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    private static let laterHalves = ["晚", "下午", "pm", "p.m."]

    private struct Length {
        var count: Int
        var unit: String
    }

    private func lengths(in units: [String: String]) -> [Length] {
        (0...line.count).compactMap { end in
            var part = InlineAnswerLine(line.prefix(end))
            guard let unit = part.take(longestOf: units.keys).flatMap({ units[$0] }) else { return nil }
            part.skipSpaces()
            if let word = part.take(longestOf: Self.englishCounts), part.startsWord, let index = Self.englishCounts.firstIndex(of: word) {
                return Length(count: index + 1, unit: unit)
            }
            return part.takeWhole(1...3660).map { Length(count: $0, unit: unit) }
        }
    }

    private var leavesOutTheHalfDay: Bool {
        !asked.lowercased().contains("m") && Self.laterHalves.contains(where: line.lowercased().contains)
    }

    private var namesNoOtherZone: Bool {
        guard let named = asked.split(separator: " ").last.map(String.init),
            let source = InlineAnswer.zones.first(where: { $0.names.contains(named) })?.zone
        else { return true }
        let known = [source, ownZone].map { $0.secondsFromGMT(for: now) }
        return ZoneNames.zones(in: line).allSatisfy { known.contains($0.secondsFromGMT(for: now)) }
    }
}

private enum ZoneNames {
    static func zones(in line: String) -> [TimeZone] {
        let words = " " + line.map { $0.isLetter && !$0.isWide ? String($0) : " " }.joined() + " "
        return chinese.filter { line.contains($0.key) }.map(\.value) + english.filter { words.contains(" \($0.key) ") }.map(\.value)
    }

    private static let chinese = InlineAnswer.zones.filter(\.isChineseName).reduce(into: [String: TimeZone]()) { found, zone in
        for name in zone.names { found[String(name.dropLast(2))] = zone.zone }
    }

    private static let english = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.reduce(
        into: ["San Francisco": "America/Los_Angeles", "Seattle": "America/Los_Angeles", "Boston": "America/New_York"]
            .compactMapValues(TimeZone.init(identifier:))
    ) { found, identifier in
        let city = identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""
        found[city] = TimeZone(identifier: identifier)
    }
}
