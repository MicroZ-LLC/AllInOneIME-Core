import Foundation

enum MessageDates {
    static func areUnread(_ text: String) -> Bool {
        !text.split(whereSeparator: \.isNewline).contains { isDated(String($0)) }
    }

    static func isDated(_ line: String) -> Bool {
        let line = line.trimmingCharacters(in: .whitespaces)
        if isTime(line) { return true }
        let (head, rest) = split(line)
        return holdsTime(head) || opensWithTime(line) || endsWithTime(line) || opensWithTime(rest)
    }

    private static func isTime(_ text: String) -> Bool {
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

    private static func holdsTime(_ head: String) -> Bool {
        guard head.count <= 80 else { return false }
        let words = head.split(whereSeparator: \.isWhitespace).map(String.init)
        for start in words.indices {
            for end in start..<words.count {
                let run = words[start...end].joined(separator: " ")
                if run.contains(where: \.isNumber), isTime(run) { return true }
            }
        }
        return false
    }

    private static func opensWithTime(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("["), let close = text.firstIndex(of: "]") else { return false }
        return isTime(String(text[text.index(after: text.startIndex)..<close]))
    }

    private static func endsWithTime(_ text: String) -> Bool {
        guard text.hasSuffix("]"), let open = text.lastIndex(of: "[") else { return false }
        return isTime(String(text[text.index(after: open)..<text.index(before: text.endIndex)]))
    }
}

extension Prompt {
    static let undatedMessages = "The dates of these messages are unknown: no date or time was read with them. "
        + "Don't guess them or assume the messages are from today."
}
