import Crypto
import Foundation

public enum AutoLanguage {
    public static let scanned = 200
    static let least = 2

    public enum Signal: String, Sendable {
        case before, remembered, messages
    }

    public static func decide(before: String?, remembered: Language?, messages: String?, among usable: [Language]) -> Language? {
        decision(before: before, remembered: remembered, messages: messages, among: usable)?.language
    }

    public static func decision(
        before: String?, remembered: Language?, messages: String?,
        among usable: [Language]
    ) -> (language: Language, signal: Signal)? {
        let french = usable.contains(.french)
        if let language = before.flatMap({ language(ofText: $0, french: french) }), usable.contains(language) {
            return (language, .before)
        }
        if let remembered, usable.contains(remembered) { return (remembered, .remembered) }
        if let language = messages.flatMap({ language(ofText: messageText($0), french: french) }), usable.contains(language) {
            return (language, .messages)
        }
        return nil
    }

    public static func language(ofText text: String, french: Bool = false) -> Language? {
        let tail = String(text.suffix(scanned))
        guard !looksLikeCode(tail) else { return nil }
        let words = tail.split(whereSeparator: \.isWhitespace).filter { !isAddressOrPath($0) }
        var counts: [Language: Int] = [:]
        for word in words {
            var latin = 0, devanagari = 0
            for scalar in word.unicodeScalars {
                if scalar.properties.isIdeographic {
                    counts[.chinese, default: 0] += 1
                } else if (0xAC00...0xD7A3).contains(scalar.value) || (0x3131...0x318E).contains(scalar.value) {
                    counts[.korean, default: 0] += 1
                } else if (0x0900...0x097F).contains(scalar.value) {
                    devanagari += 1
                } else if scalar.isASCII && scalar.properties.isAlphabetic || (0xC0...0x17F).contains(scalar.value) {
                    latin += 1
                }
            }
            if devanagari > 0 { counts[.hindi, default: 0] += 1 }
            if latin >= 2 { counts[.english, default: 0] += 1 }
        }
        guard let top = counts.max(by: { $0.value < $1.value }), top.value >= least,
            counts.filter({ $0.value == top.value }).count == 1
        else { return nil }
        guard top.key == .english else { return top.key }
        return french ? Language.of(tail, french: true) : .english
    }

    static func looksLikeCode(_ text: String, least: Int = 1) -> Bool {
        let marks = text.filter { "{}[]();=<>\\_$#*`|&^~".contains($0) }.count
        let letters = text.filter { !$0.isWhitespace }.count
        return marks >= least && marks * 8 > letters
    }

    static func isAddressOrPath(_ word: Substring) -> Bool {
        word.contains("://") || word.hasPrefix("www.") || word.hasPrefix("/") || word.hasPrefix("~/")
            || word.filter({ $0 == "/" || $0 == "\\" }).count >= 2 || word.contains("@") && word.contains(".")
    }

    public static func conversationKey(app: String?, title: String?, name: String? = nil, salt: Data?) -> String? {
        let title = title.map(conversationTitle) ?? ""
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let app, !app.isEmpty, let salt, !salt.isEmpty, !title.isEmpty || !name.isEmpty else { return nil }
        let conversation = name.isEmpty ? title : title + "\u{1F}" + name
        let text = "conversation\u{0}" + app.lowercased() + "\u{0}" + conversation
        let code = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: salt))
        return code.map { String(format: "%02x", $0) }.joined()
    }

    static let unreadMarks: Set<Character> = ["•", "●", "◦", "*"]

    public static func conversationTitle(_ title: String) -> String {
        var title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = title.first, unreadMarks.contains(first) {
            title = title.dropFirst().trimmingCharacters(in: .whitespaces)
        }
        for (open, close) in [("(", ")"), ("[", "]")] as [(Character, Character)] {
            if title.first == open, let end = title.firstIndex(of: close),
                isCount(title[title.index(after: title.startIndex)..<end])
            {
                title = title[title.index(after: end)...].trimmingCharacters(in: .whitespaces)
            }
            if title.last == close, let start = title.lastIndex(of: open),
                isCount(title[title.index(after: start)..<title.index(before: title.endIndex)])
            {
                title = title[..<start].trimmingCharacters(in: .whitespaces)
            }
        }
        let words = title.split(separator: " ", omittingEmptySubsequences: false)
        if words.contains(where: isBracketedCount) { title = words.filter { !isBracketedCount($0) }.joined(separator: " ") }
        return title
    }

    private static func isBracketedCount(_ word: Substring) -> Bool {
        guard word.count > 2, let open = word.first, let close = word.last,
            open == "(" && close == ")" || open == "[" && close == "]"
        else { return false }
        return isCount(word.dropFirst().dropLast())
    }

    private static func isCount(_ text: Substring) -> Bool {
        let digits = text.last == "+" ? text.dropLast() : text
        return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    static let englishBeforeScan = 40

    public static func endsInEnglishWord(_ before: String?) -> Bool {
        guard let before, before.last == " ", !String(before.suffix(englishBeforeScan)).containsHan else { return false }
        var word = before.dropLast()
        if word.last == "," { word = word.dropLast() }
        let letters = word.reversed().prefix { $0.isASCII && ($0.isLetter || $0 == "'") }
        return letters.contains(where: \.isLetter) && (letters.count == word.count || !isWordCharacter(word.dropLast(letters.count).last))
    }

    public static func spaceBefore(after before: String?) -> Bool {
        guard let last = before?.last else { return false }
        return last.isASCII && (last.isLetter || last.isNumber)
    }

    private static func isWordCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.isLetter || character.isNumber
    }
}

public struct ConversationRead: Equatable, Sendable {
    public struct Parts: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let title = Parts(rawValue: 1 << 0)
        public static let text = Parts(rawValue: 1 << 1)
        public static let messages = Parts(rawValue: 1 << 2)
    }

    public var title: String?
    public var name: String?
    public var before: String?
    public var messages: String?
    public var titleIsSpecific: Bool
    public var inToolbar: Bool

    public init(
        title: String? = nil, name: String? = nil, before: String? = nil, messages: String? = nil,
        titleIsSpecific: Bool = false, inToolbar: Bool = false
    ) {
        self.title = title
        self.name = name
        self.before = before
        self.messages = messages
        self.titleIsSpecific = titleIsSpecific
        self.inToolbar = inToolbar
    }

    var named: Bool { !(name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
}
