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
        guard wrong != right, !(wrong + right).contains(where: { $0.isNumber || $0.isNewline }) else { return false }
        return (wrong + right).contains(where: \.isWideLetter) ? soundsTheSame : isOneKeyApart
    }

    private var soundsTheSame: Bool {
        guard wrong.count == right.count else { return false }
        let changed = zip(wrong, right).filter { $0 != $1 }
        guard (1...Self.mostChanged).contains(changed.count) else { return false }
        return changed.allSatisfy { Syllable.areClose($0, $1) && !Self.isTheSameCharacter($0, $1) }
    }

    private static func isTheSameCharacter(_ one: Character, _ other: Character) -> Bool {
        simplified(one) == simplified(other)
    }

    private static func simplified(_ character: Character) -> String {
        String(character).applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? String(character)
    }

    private var isOneKeyApart: Bool {
        let (typed, meant) = (wrong.lowercased(), right.lowercased())
        guard typed.count >= Self.shortestWord, typed != meant, (typed + meant).allSatisfy({ $0.isLetter || $0 == "'" }) else {
            return false
        }
        return OneKey.isBetween(typed, meant) || Self.withoutDoubles(typed) == Self.withoutDoubles(meant)
    }

    private static func withoutDoubles(_ word: String) -> String {
        word.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }
}

enum OneKey {
    static func isBetween(_ one: String, _ other: String) -> Bool {
        let (a, b) = (Array(one), Array(other))
        guard a != b, abs(a.count - b.count) <= 1 else { return false }
        let start = zip(a, b).prefix { $0 == $1 }.count
        let (restOfA, restOfB) = (a[start...], b[start...])
        if a.count > b.count { return restOfA.dropFirst().elementsEqual(restOfB) }
        if a.count < b.count { return restOfB.dropFirst().elementsEqual(restOfA) }
        if restOfA.dropFirst().elementsEqual(restOfB.dropFirst()) { return true }
        return restOfA.prefix(2).elementsEqual(restOfB.prefix(2).reversed()) && restOfA.dropFirst(2).elementsEqual(restOfB.dropFirst(2))
    }
}

enum Syllable {
    static func areClose(_ one: Character, _ other: Character) -> Bool {
        guard let first = spelled(one), let second = spelled(other) else { return false }
        if first == second { return true }
        return first.count > 1 && second.count > 1 && OneKey.isBetween(first, second)
    }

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
