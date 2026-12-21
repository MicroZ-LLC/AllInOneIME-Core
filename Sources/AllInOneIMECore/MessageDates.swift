import Foundation

enum MessageDates {
    static func areUnread(_ text: String) -> Bool {
        !text.split(whereSeparator: \.isNewline).contains { isDated(String($0)) }
    }

    static func isDated(_ line: String) -> Bool { time(of: line) != nil }

    static func time(of line: String) -> String? {
        let line = line.trimmingCharacters(in: .whitespaces)
        if isTime(line) { return line }
        let (head, rest) = split(line)
        return openingTime(line) ?? longestTime(in: head) ?? openingTime(rest) ?? closingTime(line)
    }

    static func isTime(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        let bare = text.allSatisfy { $0.isNumber || $0.isWhitespace }
        return !text.isEmpty && !bare && (ChatTranscript.isTime(text) || AutoLanguage.isTimeOrDate(text))
    }

    private static func split(_ line: String) -> (head: String, rest: String) {
        let characters = Array(line)
        for index in characters.indices {
            let separator = characters[index] == "：" || characters[index] == ":" && (index + 1 == characters.count || characters[index + 1] == " ")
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
    static let undatedMessages = "The dates of these messages are unknown: no date or time was read with them. "
        + "Don't guess them or assume the messages are from today."
}
