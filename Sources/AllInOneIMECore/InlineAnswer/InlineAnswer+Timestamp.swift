import Foundation

extension InlineAnswer {
    static let timestamp = Finder(kind: .timestamp) { line, setting in
        timestampForms.compactMap { form in
            var line = line
            guard let typed = line.takeDigits(form.digits...form.digits), form.seconds.contains(typed / form.perSecond),
                standsAlone(line)
            else { return nil }
            let moment = Date(timeIntervalSince1970: Double(typed / form.perSecond))
            return Match(length: form.digits) { $0.written(minute(moment, setting.calendar())) }
        }
    }

    private struct TimestampForm: Sendable {
        var digits: Int
        var perSecond: Int
        var seconds = 1_000_000_000...1_999_999_999
    }

    private static let timestampForms = [TimestampForm(digits: 10, perSecond: 1), TimestampForm(digits: 13, perSecond: 1000)]

    private static let joinsDigits: Set<Character> = Set("+-−.,/?&@#_%$€£¥￥*\\")

    private static let numberNames = [
        "qq", "电话", "電話", "手机", "手機", "订单", "訂單", "号", "號", "群", "编码", "編碼", "tel", "call", "phone", "mobile", "order", "id", "no.",
        "number",
    ]

    private static func namesAnotherNumber(_ before: InlineAnswerLine) -> Bool {
        var line = before
        line.skipSpaces()
        if line.take(longestOf: [":", "：", "#"]) != nil { line.skipSpaces() }
        guard let name = line.take(longestOf: numberNames) else { return false }
        return !name.allSatisfy(\.isASCII) || line.startsWord
    }

    private static func standsAlone(_ before: InlineAnswerLine) -> Bool {
        guard let last = before.last else { return before.startsLine }
        let word = before.characters[..<before.end].reversed().prefix { !$0.isWhitespace }
        guard !word.contains(where: { "/?&@".contains($0) }), !joinsDigits.contains(last), !last.isNumber, last.isWide || !last.isLetter
        else { return false }
        guard !namesAnotherNumber(before) else { return false }
        var earlier = before
        guard earlier.skipSpaces(), let previous = earlier.last else { return true }
        return !(previous.isASCII && previous.isNumber) && previous != "+" && previous != "-" && previous != ")"
    }

    private static func minute(_ moment: Date, _ calendar: Calendar) -> String {
        let read = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        return String(format: "%04d-%02d-%02d %02d:%02d", read.year ?? 0, read.month ?? 0, read.day ?? 0, read.hour ?? 0, read.minute ?? 0)
    }
}
