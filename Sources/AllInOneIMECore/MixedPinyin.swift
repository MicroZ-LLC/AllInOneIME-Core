import Foundation

public struct MixedPinyin: Equatable, Sendable {
    enum Piece: Equatable, Sendable {
        case pinyin([String])
        case english(String)
    }

    public let letters: String
    let pieces: [Piece]
    let blank: String

    public func written(_ chinese: ([String]) -> String?) -> String? {
        var text = "", afterEnglish = false
        for piece in pieces {
            switch piece {
            case let .pinyin(run):
                guard let found = chinese(run) else { return nil }
                text += (afterEnglish ? " " : "") + found
            case let .english(word):
                text += (text.isEmpty ? "" : " ") + word
            }
            if case .english = piece { afterEnglish = true } else { afterEnglish = false }
        }
        return text + (afterEnglish ? blank : "")
    }
}

extension TypedPinyin {
    static let surelyPinyin: Set<String> = Set(
        ("wo ni ta de le shi zai yao gei zhe na bu jiu dou mei shuo xiang hao hui qu lai kan zuo ba ma ne hai ye dui yi ge xie zhi dao "
            + "xian zhong guo zi ren shang xia dian kai tian nian yue chi mai zou deng rang bei cai gen dong "
            + "hen wangle shanghai").split(separator: " ").map { String($0) })

    static let usuallyEnglish: Set<String> = Set(
        ("base bike cake case chance change cute dance data date demo face fade game guide house human issue lane line machine media "
            + "menu mode mouse nice page panda piece queue range rate rule sale same scene sense share side site size suite taxi tone tune "
            + "wife wine").split(separator: " ").map { String($0) })

    private struct Word {
        enum Kind { case pinyin, likely, unsure, english }

        var text: String
        var kind: Kind
        var syllables: Int
        var isEveryday: Bool
        var isChinese = false
        var isSure: Bool { kind == .pinyin }

        init(_ text: String, _ isEnglish: (String) -> Bool) {
            self.text = text
            isEveryday = Autocomplete.everydayWords.contains(text.lowercased())
            let count = TypedPinyin.syllables(in: text)?.lowerBound
            syllables = count ?? 0
            if count == nil || usuallyEnglish.contains(text) {
                kind = .english
            } else if isEveryday || everydayPinyin.contains(text) {
                kind = .unsure
            } else if surelyPinyin.contains(text) || !isEnglish(text) {
                kind = .pinyin
            } else {
                kind = count == 1 ? .likely : .english
            }
            isChinese = kind == .pinyin
        }
    }

    public func mixed(isEnglish: (String) -> Bool) -> MixedPinyin? {
        guard !isWholePinyin(isEnglish: isEnglish), !endsInAWordBegun(isEnglish) else { return nil }
        var read = words.map { Word($0, isEnglish) }
        Self.joinLikely(&read)
        Self.joinUnsure(&read)
        guard let first = read.firstIndex(where: \.isChinese), Self.isMostlyPinyin(read) else { return nil }
        let taken = read[first...]
        return MixedPinyin(
            letters: taken.map(\.text).joined(separator: " ") + blank, pieces: Self.pieces(of: taken), blank: blank)
    }

    private func endsInAWordBegun(_ isEnglish: (String) -> Bool) -> Bool {
        guard blank.isEmpty, let last = words.last, last == last.lowercased(), last.allSatisfy(\.isLetter) else { return false }
        return Self.syllables(in: last) == nil && !isEnglish(last)
    }

    private static func joinLikely(_ words: inout [Word]) {
        for at in words.indices.dropFirst() where words[at].kind == .likely && words[at - 1].isChinese { words[at].isChinese = true }
        for at in words.indices.dropLast().reversed() where words[at].kind == .likely && words[at + 1].isChinese {
            words[at].isChinese = true
        }
    }

    private static func joinUnsure(_ words: inout [Word]) {
        let sure = words.map(\.isChinese)
        for at in words.indices where words[at].kind == .unsure {
            let after = at > 0 && sure[at - 1], before = at + 1 < words.count && sure[at + 1]
            switch words[at].text {
            case "women": words[at].isChinese = true
            case "men": words[at].isChinese = after && ["wo", "ni", "ta"].contains(words[at - 1].text)
            case "he", "you": words[at].isChinese = after && (at + 1 == words.count || words[at + 1].kind != .unsure)
            default: words[at].isChinese = after && before && words[at].syllables == 1
            }
        }
    }

    private static func isMostlyPinyin(_ words: [Word]) -> Bool {
        let chinese = words.filter(\.isChinese), english = words.filter { !$0.isChinese }
        let syllables = chinese.reduce(0) { $0 + $1.syllables }
        return syllables >= fewestSyllables && chinese.filter(\.isSure).reduce(0) { $0 + $1.syllables } >= fewestSyllables - 1
            && english.count <= syllables && english.filter(\.isEveryday).count * fewestSyllables <= syllables
            && !isDrawnOut(chinese.map(\.text))
    }

    private static func pieces(of words: ArraySlice<Word>) -> [MixedPinyin.Piece] {
        words.reduce(into: []) { pieces, word in
            if !word.isChinese {
                pieces.append(.english(word.text))
            } else if case let .pinyin(run)? = pieces.last {
                pieces[pieces.count - 1] = .pinyin(run + [word.text])
            } else {
                pieces.append(.pinyin([word.text]))
            }
        }
    }
}
