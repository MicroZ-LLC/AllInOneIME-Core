import Foundation

public struct EnglishModeWords: Sendable {
    private enum Phase: Sendable {
        case start
        case word
        case closed
        case spoilt
    }

    private var phase = Phase.start
    private var letters = ""
    private var since: TimeInterval = 0
    private var ended: (word: String, at: TimeInterval)?
    private var last: TimeInterval?

    static let opening: Set<Character> = ["(", "[", "{", "\"", "'", "“", "‘", "¿", "¡"]
    static let closing: Set<Character> = [",", ".", ";", ":", "!", "?", ")", "]", "}", "\"", "'", "”", "’", "…"]

    public init() {}

    public mutating func typed(_ key: KeyEvent, english: Bool, at time: TimeInterval,
                               pointerUsedSince: (TimeInterval) -> Bool) -> [String] {
        defer { last = time }
        guard key.modifiers.isDisjoint(with: [.command, .control]) else { return moved() }
        switch key.key {
        case .backspace, .forwardDelete:
            return moved()
        case .space, .enter, .keypadEnter:
            return boundary(at: time, pointerUsedSince)
        case .tab, .escape:
            defer { spoil() }
            return stand(pointerUsedSince)
        case .character:
            guard let text = key.printableText else { return moved() }
            if text.allSatisfy(\.isWhitespace) { return boundary(at: time, pointerUsedSince) }
            let stood = stand(pointerUsedSince)
            for character in text { add(character, english: english, at: time, pointerUsedSince) }
            return stood
        default:
            return moved()
        }
    }

    public mutating func inputMethodTook(inserting text: String?, at time: TimeInterval,
                                         pointerUsedSince: (TimeInterval) -> Bool) -> [String] {
        defer { last = time }
        let stood = stand(pointerUsedSince)
        if let end = text?.last {
            letters = ""
            phase = end.isWhitespace || Composer.isCJK(end) ? .start : .spoilt
        } else if phase == .word || phase == .closed {
            spoil()
        }
        return stood
    }

    public mutating func leftEnglish(at time: TimeInterval, pointerUsedSince: (TimeInterval) -> Bool) -> [String] {
        boundary(at: time, pointerUsedSince)
    }

    public mutating func leftField() -> [String] {
        let stood = (ended.map { [$0.word] } ?? []) + (phase == .closed ? [letters] : [])
        self = EnglishModeWords()
        return stood
    }

    private mutating func add(_ character: Character, english: Bool, at time: TimeInterval,
                              _ pointerUsedSince: (TimeInterval) -> Bool) {
        let letter = english && character.isASCII && character.isLetter
        switch phase {
        case .start:
            if letter {
                (phase, letters, since) = (.word, String(character), last ?? time)
            } else if !Self.opening.contains(character) {
                phase = .spoilt
            }
        case .word:
            if letter {
                letters.append(character)
                if letters.count > EnglishWords.maxLearned { spoil() }
            } else if Self.closing.contains(character), !pointerUsedSince(since) {
                phase = .closed
            } else {
                spoil()
            }
        case .closed:
            if !Self.closing.contains(character) { spoil() }
        case .spoilt:
            break
        }
    }

    private mutating func boundary(at time: TimeInterval, _ pointerUsedSince: (TimeInterval) -> Bool) -> [String] {
        let stood = stand(pointerUsedSince)
        if phase == .word && !pointerUsedSince(since) || phase == .closed { ended = (letters, time) }
        (phase, letters) = (.start, "")
        return stood
    }

    private mutating func stand(_ pointerUsedSince: (TimeInterval) -> Bool) -> [String] {
        defer { ended = nil }
        guard let ended, !pointerUsedSince(ended.at) else { return [] }
        return [ended.word]
    }

    private mutating func moved() -> [String] {
        ended = nil
        spoil()
        return []
    }

    private mutating func spoil() {
        (phase, letters) = (.spoilt, "")
    }
}
