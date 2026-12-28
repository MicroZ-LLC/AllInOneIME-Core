import Foundation

extension EnglishWords {
    static func looksSecret(_ text: String, hidden: [String]) -> Bool {
        holdsSecret(text, hidden: hidden) || looksRandom(text)
    }

    static func holdsSecret(_ text: String, hidden: [String]) -> Bool {
        let letters = key(text)
        if hidden.contains(where: {
            let word = key($0); return !word.isEmpty && letters.contains(word)
        }) {
            return true
        }
        if !Redaction.find(text, settings: RedactionSettings(enabled: true, customWords: hidden)).isEmpty { return true }
        return Redaction.isKey(text)
    }

    static func isPlainName(_ text: String) -> Bool {
        !looksRandom(text)
            && text.split(separator: " ").allSatisfy { word in
                word.count <= 15 && word.allSatisfy { $0.isASCII && $0.isLetter } && word.dropFirst().allSatisfy(\.isLowercase)
            }
    }

    static func looksRandom(_ text: String) -> Bool {
        let k = key(text)
        let digits = k.filter(\.isNumber).count
        if digits >= 3, digits * 2 >= k.count { return true }
        var consonants = 0, repeated = 1
        var previous: Character?
        for c in k {
            consonants = c.isLetter && !"aeiouy".contains(c) ? consonants + 1 : 0
            repeated = c == previous ? repeated + 1 : 1
            previous = c
            if consonants >= 6 || repeated >= 3 { return true }
        }
        return false
    }
}
