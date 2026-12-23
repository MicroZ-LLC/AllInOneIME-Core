import Foundation

extension AutoLanguage {
    static let repeatedLine = 24

    static func messageText(_ messages: String) -> String {
        let lines = messages.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !isTimeOrDate($0) }
        var seen: [String: Int] = [:]
        for line in lines where line.count <= repeatedLine { seen[line, default: 0] += 1 }
        return lines.filter { (seen[$0] ?? 0) < 2 }.joined(separator: "\n")
    }

    static let timeWords: Set<String> = [
        "am", "pm", "at", "today", "yesterday",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "mon", "tue", "tues", "wed", "thu", "thur", "thurs", "fri", "sat", "sun",
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
        "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]

    private static let ordinalEndings: Set<String> = ["st", "nd", "rd", "th"]

    static let timeCharacters = Set("上下中午晚凌晨早傍今昨前後天星期周週礼拜日年月号时分秒点一二三四五六七八九十〇零")

    static let weekdayMarks = #"[月火水木金土日]曜日?|[(（](?:[月火水木金土日]|(?:周|週|星期)[一二三四五六日天])[)）]"#

    static func isTimeOrDate(_ line: String) -> Bool {
        var word = "", any = false, followsNumber = false
        for character in line.replacingOccurrences(of: weekdayMarks, with: " 日 ", options: .regularExpression).lowercased() + " " {
            if character.isASCII && character.isLetter || character == "." && !word.isEmpty {
                word.append(character)
                continue
            }
            if !word.isEmpty {
                let bare = word.replacingOccurrences(of: ".", with: "")
                guard timeWords.contains(bare) || followsNumber && ordinalEndings.contains(bare) else { return false }
                (word, any) = ("", true)
            }
            followsNumber = character.isNumber
            if character.isNumber || timeCharacters.contains(character) {
                any = true
            } else if !(character.isWhitespace || ":/-.,，、·".contains(character)) {
                return false
            }
        }
        return any
    }
}
