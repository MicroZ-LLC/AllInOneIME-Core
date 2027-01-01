import Foundation

public struct TypingFix: Equatable, Sendable {
    public var wrong: String
    public var right: String

    public init(wrong: String, right: String) {
        (self.wrong, self.right) = (wrong, right)
    }

    static let mostChanged = 2
    static let shortestWord = 3

    var isASlip: Bool {
        guard wrong != right, !(wrong + right).contains(where: \.isNewline), !turnsTheMeaning else { return false }
        return (wrong + right).contains(where: \.isWideLetter) ? soundsTheSame : isOneKeyApart
    }

    var mayBeUnfinished: Bool { right.hasPrefix(wrong) || wrong.hasPrefix(right) }

    private static func isANumber(_ character: Character) -> Bool {
        character.isNumber && !character.isWideLetter || "零〇一二三四五六七八九十百千万萬亿億两兩俩倆仨壹贰貳叁參肆伍陆陸柒捌玖拾佰仟".contains(character)
    }

    private var turnsTheMeaning: Bool {
        if zip(wrong, right).contains(where: { pair in
            pair.0 != pair.1 && Self.opposites.contains { $0.contains(pair.0) && $0.contains(pair.1) }
        }) {
            return (wrong + right).contains(where: \.isWideLetter)
        }
        if Self.dates.contains(wrong), Self.dates.contains(right) { return true }
        return Self.isANo(wrong) != Self.isANo(right) && (Self.isANo(wrong) || Self.yes.contains(wrong))
    }

    private static func isANo(_ word: String) -> Bool {
        ["no", "not", "nor", "never", "cant", "cannot", "wont", "dont", "doesnt", "didnt", "isnt", "arent", "wasnt"].contains(word)
            || word.hasSuffix("n't")
    }

    private static let opposites: [Set<Character>] = [["买", "卖", "買", "賣"], ["他", "她", "它", "牠", "祂"]]
    private static let yes: Set = [
        "can", "won", "now", "note", "do", "does", "did", "is", "are", "was", "were", "has", "have", "had", "would", "could", "should",
    ]
    private static let dates: Set = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec", "june", "july", "mon", "tue", "wed", "thu",
        "fri",
        "sat", "sun", "sunday", "monday",
    ]

    private var soundsTheSame: Bool {
        guard wrong.count == right.count else { return false }
        let changed = zip(wrong, right).filter { $0 != $1 }
        guard (1...Self.mostChanged).contains(changed.count) else { return false }
        return changed.allSatisfy {
            !Self.isANumber($0) && !Self.isANumber($1) && ChineseSound.isTheSame($0, $1) && !ChineseSound.isOneCharacter($0, $1)
        }
    }

    private var isOneKeyApart: Bool {
        guard wrong.count >= Self.shortestWord, (wrong + right).allSatisfy({ $0.isLetter && $0.isLowercase || $0 == "'" }),
            !Self.numberWords.contains(wrong), !Self.numberWords.contains(right)
        else { return false }
        return OneKey.isBetween(wrong, right)
    }

    private static let numberWords: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty",
        "ninety", "hundred", "thousand", "million", "billion", "first", "second", "third", "fourth", "fifth", "sixth",
        "seventh", "eighth", "ninth", "tenth", "zero", "half", "once", "twice",
    ]
}

enum OneKey {
    static func isBetween(_ typed: String, _ meant: String) -> Bool {
        let (a, b) = (Array(typed), Array(meant))
        guard a != b, abs(a.count - b.count) <= 1 else { return false }
        let start = zip(a, b).prefix { $0 == $1 }.count
        let (restOfA, restOfB) = (a[start...], b[start...])
        if a.count > b.count { return restOfA.dropFirst().elementsEqual(restOfB) }
        if a.count < b.count { return restOfB.dropFirst().elementsEqual(restOfA) }
        if restOfA.dropFirst().elementsEqual(restOfB.dropFirst()) || withoutDoubles(typed) == withoutDoubles(meant) { return true }
        return restOfA.prefix(2).elementsEqual(restOfB.prefix(2).reversed()) && restOfA.dropFirst(2).elementsEqual(restOfB.dropFirst(2))
    }

    private static func withoutDoubles(_ word: String) -> String { word.reduce(into: "") { if $0.last != $1 { $0.append($1) } } }
}

enum ChineseSound {
    static func isTheSame(_ one: Character, _ other: Character) -> Bool {
        guard let first = spelled(one), let second = spelled(other) else { return false }
        return first == second
    }

    static func isOneCharacter(_ one: Character, _ other: Character) -> Bool { simplified(one) == simplified(other) }

    private static func simplified(_ character: Character) -> String {
        if let usual = variants[character] { return usual }
        return String(character).applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? String(character)
    }

    private static let variants: [Character: String] = [
        "妳": "你", "牠": "它", "祂": "他", "峯": "峰", "麪": "面", "羣": "群", "裏": "里", "爲": "为", "喫": "吃", "著": "着",
    ]

    private static func spelled(_ character: Character) -> String? {
        guard character.isWideLetter, let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
            var syllable = ClipboardFilter.syllable(scalar)
        else { return nil }
        for (retroflex, flat) in [("zh", "z"), ("ch", "c"), ("sh", "s")] where syllable.hasPrefix(retroflex) {
            syllable = flat + syllable.dropFirst(2)
        }
        return syllable.hasSuffix("ng") ? String(syllable.dropLast()) : syllable
    }
}
