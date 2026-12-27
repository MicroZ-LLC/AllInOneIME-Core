import Foundation

enum MessageDates {
    private static let month = #"(?:[1１][0-2０-２]|[0０]?[1-9１-９])"#
    private static let day = #"(?:[3３][01０１]|[12１２]\d|[0０]?[1-9１-９])"#
    private static let hour = #"(?:[2２][0-4０-４]|[01０１]?\d)"#
    private static let sixtieth = #"[0-5０-５]?\d"#
    private static let monthAndDay = #"(?:\#(month)[/.\-]\#(day)|\#(day)[/.\-]\#(month))"#
    private static let slashed = #"(?:\#(month)/\#(day)|\#(day)/\#(month))"#
    private static let noNumberBefore = #"(?<![\d.:/\-])"#
    private static let noNumberAfter = #"(?!\d|[.:/\-]\d)"#

    private static let clockShape = #"(?<![\d.:：])\#(hour)[:：][0-5０-５]\d(?:[:：][0-5０-５]\d)?(?!\d|[.:：]\d)"#
    private static let clock = LinePattern(clockShape)

    private static let fullDates: [LinePattern] = [
        #"\#(noNumberBefore)\d{4}([/.\-])\#(month)\1\#(day)\#(noNumberAfter)"#,
        #"\#(noNumberBefore)\#(monthAndDay)[/.\-]\d{4}\#(noNumberAfter)"#,
        #"\#(noNumberBefore)\#(slashed)/\d{2}\#(noNumberAfter)"#,
        #"(?<!\d)\d{4}年"#,
        #"(?<!\d)\#(month)月(?:\#(day)(?!\d)[日号]?)?"#,
        #"(?<!\d)\#(day)[日号]"#,
        #"(?<!\d)\#(hour)[时点](?:\#(sixtieth)(?!\d))?"#,
        #"(?<!\d)\#(sixtieth)[分秒]"#,
    ].map(LinePattern.init)

    private static let slashDate = LinePattern(#"\#(noNumberBefore)\#(slashed)\#(noNumberAfter)"#)
    private static let shortDate = LinePattern(#"\#(noNumberBefore)\#(month)[.\-]\#(day)\#(noNumberAfter)"#)
    private static let wordedNumber = LinePattern(
        #"(?<!\d|\d[.:/\-])(?:(?:[1１][9９]|[2２][0０])\d{2}|\#(day))(?!\d|[.:/\-]\d|,\d{3}(?!\d))"#)

    private static let openingClock = LinePattern(#"^\s*(?:(?:上午|早上|凌晨|下午|傍晚|晚上|中午|午前|午後)\s*)?"# + clockShape)
    private static let chineseMonthAndDay = LinePattern(#"(?<!\d)\#(month)月\#(day)(?!\d)[日号]?"#)
    private static let numeralDate = LinePattern("[一二三四五六七八九十]{1,3}月[一二三四五六七八九十]{1,3}[日号]")
    private static let namedDay = LinePattern("(?:周|週|星期|礼拜)[一二三四五六日天]|[昨今前]天|[昨今]日|[月火水木金土日]曜")
    private static let fraction = LinePattern(#"^\s*\d{1,2}/\d{1,2}\s*$"#)

    private static let ownTimeWords: Set<String> = [
        "tomorrow", "tonight", "at", "by", "from", "until", "before", "after", "around", "since", "meet", "meeting",
        "lunch", "dinner", "call", "let's", "see", "明天", "后天", "今晚", "明早", "明晚", "下周", "开会",
    ]

    static let longestTime = 8

    static func note(on messages: String) -> String? {
        days(in: messages).contains { $0 != .unstated } ? nil : undatedNote(on: messages)
    }

    static func undatedNote(on messages: String) -> String {
        days(in: messages).contains(.unstated) ? Prompt.messagesWithoutDays : Prompt.undatedMessages
    }

    private static func days(in messages: String) -> [MessageTime.Day] {
        messages.split(whereSeparator: \.isNewline).map(String.init).compactMap { line in
            guard isTime(line) else { return time(of: line).map { day(of: $0) } }
            return isMessageLikeATime(line) && time(of: line) == nil ? nil : day(ofLine: line)
        }
    }

    private static func day(ofLine line: String) -> MessageTime.Day {
        guard !openingClock.isIn(line) || namesYear(line) else { return .unstated }
        let day = day(of: line)
        guard case .text = day, !holdsMonthAndDay(line), !namesADay(line) else { return day }
        return .unstated
    }

    private static func namesYear(_ text: String) -> Bool {
        if case .date = MessageTime.day(of: text) { return true }
        return holds(Array(fullDates.prefix(3)), text)
    }

    private static func isFraction(_ line: String) -> Bool { fraction.isIn(line) }

    private static func day(of text: String) -> MessageTime.Day {
        let day = MessageTime.day(of: text)
        guard case .text = day, !holdsDate(text), !namesADay(text) else { return day }
        return .unstated
    }

    private static func namesADay(_ text: String) -> Bool { namedDay.isIn(text) }

    private static func holdsDate(_ text: String) -> Bool { holds(fullDates.prefix(6) + [slashDate, numeralDate], text) }

    private static func holdsMonthAndDay(_ text: String) -> Bool {
        holds(fullDates.prefix(3) + [slashDate, numeralDate, chineseMonthAndDay], text)
    }

    private static func holds(_ shapes: [LinePattern], _ text: String) -> Bool {
        shapes.contains { $0.isIn(text) } || clock.isIn(text) && shortDate.isIn(text)
    }

    static func isDated(_ line: String) -> Bool { time(of: line) != nil }

    static func isDayLine(_ line: String) -> Bool { isTime(line) && !isFraction(line) && day(ofLine: line) != .unstated }

    static func tellsADay(_ message: String) -> Bool {
        guard !isTime(message) else { return isDayLine(message) }
        return time(of: String(message.prefix { !$0.isNewline })).map { day(of: $0) != .unstated } ?? false
    }

    static func isMessageLikeATime(_ line: String) -> Bool {
        isTime(line) && (isFraction(line) || day(ofLine: line) != day(of: line))
    }

    static func isDateLine(_ line: String) -> Bool {
        guard isTime(line), !isFraction(line) else { return false }
        switch day(ofLine: line) {
        case .date, .monthDay: return true
        case .text: return holdsMonthAndDay(line)
        case .unstated, .relative, .weekday: return false
        }
    }

    static func time(of line: String) -> String? {
        let line = line.trimmingCharacters(in: .whitespaces)
        if isMessageLikeATime(line) { return openingClockTime(line.split(whereSeparator: \.isWhitespace).map(String.init)[...]) }
        if isTime(line) { return line }
        let (head, rest) = split(line)
        return openingTime(line) ?? longestTime(in: head) ?? openingTime(rest) ?? closingTime(line) ?? messageRowTime(line)
    }

    static func hasOnlyDateNumbers(_ text: String) -> Bool {
        guard holdsDigit(text) else { return true }
        var patterns = fullDates + [clock, slashDate]
        if clock.isIn(text) { patterns.append(shortDate) }
        if holdsTimeWord(text) { patterns.append(wordedNumber) }
        return !holdsDigit(patterns.reduce(text) { $1.blanked(in: $0) })
    }

    private static func holdsDigit(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x30...0x39).contains($0.value) || (0xFF10...0xFF19).contains($0.value) }
    }

    private static func holdsTimeWord(_ text: String) -> Bool {
        text.lowercased().split { !($0.isASCII && $0.isLetter || $0 == ".") }
            .contains { AutoLanguage.timeWords.contains($0.replacingOccurrences(of: ".", with: "")) }
    }

    private static func messageRowTime(_ line: String) -> String? {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        for count in 1...4 where count < words.count {
            guard isSenderWord(words[count - 1]) else { return nil }
            if let time = openingClockTime(words[count...].prefix(longestTime)) { return time }
        }
        return nil
    }

    private static func isSenderWord(_ word: String) -> Bool {
        guard !word.hasSuffix(":"), !word.hasSuffix("："), let first = word.first else { return false }
        let bare = word.trimmingCharacters(in: .punctuationCharacters).lowercased()
        return first.isLetter && (first.isUppercase || !first.isCased)
            && !ownTimeWords.contains(bare) && !AutoLanguage.timeWords.contains(bare) && !isTime(bare)
    }

    static func openingClockTime(_ words: ArraySlice<String>) -> String? {
        words.indices.reversed().lazy.map { words[...$0].joined(separator: " ") }.first { text in
            guard let clock = clock.range(in: text), isTime(text) else { return false }
            let stamp = String(text[clock.lowerBound...])
            return MessageTime.day(of: stamp) == .unstated || namesYear(stamp)
        }
    }

    static func isTime(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        let bare = text.allSatisfy { $0.isNumber || $0.isWhitespace }
        return !text.isEmpty && !bare && (ChatTranscript.isTime(text) || AutoLanguage.isTimeOrDate(text))
            && hasOnlyDateNumbers(text)
    }

    private static func split(_ line: String) -> (head: String, rest: String) {
        let characters = Array(line)
        for index in characters.indices {
            let separator =
                characters[index] == "：" || characters[index] == ":" && (index + 1 == characters.count || characters[index + 1] == " ")
            if separator { return (String(characters[..<index]), String(characters[(index + 1)...])) }
        }
        return ("", line)
    }

    private static func longestTime(in head: String) -> String? {
        guard head.count <= 80 else { return nil }
        let words = head.split(whereSeparator: \.isWhitespace).map(String.init)
        for length in stride(from: words.count, to: 0, by: -1) {
            for start in 0...(words.count - length) {
                let run = words[start..<(start + length)].joined(separator: " ")
                if run.contains(where: \.isNumber), isTime(run) { return run }
            }
        }
        return nil
    }

    private static func openingTime(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("["), let close = text.firstIndex(of: "]") else { return nil }
        return timeText(text[text.index(after: text.startIndex)..<close])
    }

    private static func closingTime(_ text: String) -> String? {
        guard text.hasSuffix("]"), let open = text.lastIndex(of: "[") else { return nil }
        return timeText(text[text.index(after: open)..<text.index(before: text.endIndex)])
    }

    private static func timeText(_ text: Substring) -> String? {
        let text = String(text)
        return isTime(text) ? text : nil
    }
}

extension Prompt {
    static let undatedMessages =
        "The dates of these messages are unknown: no date or time was read with them. "
        + "Don't guess them or assume the messages are from today."
    static let messagesWithoutDays =
        "The days of these messages are unknown: only clock times were read with them. "
        + "Don't guess them or assume the messages are from today."
}
