import Foundation

public struct StartGame: Equatable, Sendable {
    public enum Level: String, CaseIterable, Sendable { case sum, clipboard, chinese, emoji, improve }

    public enum Way: Equatable, Sendable { case typed, magicKey, clipboardHistory, selection, answer }

    public enum Said: Equatable, Sendable { case nothing, passed, anotherWay, anotherText }

    public enum Key: Equatable, Sendable { case magicKey, text(String), history, selectAll, down, enter }

    public static let sum = "486/3", sumAnswer = "162"
    public static let letters = "xiawusandian"
    public static let emojiName = "party", emoji = "🎉"

    public let address: String
    public let sentence: String
    public private(set) var levels: [Level]
    public private(set) var passed: Set<Level> = []
    private var index = 0, ended = false

    public init(address: String, sentence: String, typesPinyin: Bool) {
        (self.address, self.sentence) = (address, sentence)
        levels = [.sum, .clipboard, typesPinyin ? .chinese : .emoji]
    }

    public var level: Level? { levels.indices.contains(index) ? levels[index] : nil }

    public var number: Int { min(index, levels.count - 1) + 1 }

    public var levelPassed: Bool { level.map(passed.contains) ?? false }

    public var startText: String {
        switch level {
        case .chinese: Self.letters
        case .improve: sentence
        case .sum, .clipboard, .emoji, nil: ""
        }
    }
}

extension StartGame {
    public mutating func put(_ text: String, by way: Way) -> Said {
        guard let level, !levelPassed else { return .nothing }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != startText else { return .nothing }
        guard isAnswer(text, to: level) else { return way == .typed ? .nothing : .anotherText }
        guard way == level.way else { return level == .improve && way == .typed ? .nothing : .anotherWay }
        passed.insert(level)
        return .passed
    }

    public mutating func next() {
        if levelPassed { index += 1 }
    }

    public mutating func skip() {
        if level != nil { index += 1 }
    }

    public mutating func skipAll() { (index, ended) = (levels.count, true) }

    public mutating func typesPinyin(_ types: Bool) {
        guard index < 2 else { return }
        levels[2] = types ? .chinese : .emoji
    }

    public mutating func aiIsReady() {
        if !ended, !levels.contains(.improve) { levels.append(.improve) }
    }

    private func isAnswer(_ text: String, to level: Level) -> Bool {
        switch level {
        case .sum: text == Self.sumAnswer
        case .clipboard: text == address
        case .chinese: text.unicodeScalars.contains { $0.properties.isIdeographic }
        case .emoji: text == Self.emoji
        case .improve: true
        }
    }
}

extension StartGame {
    public func nextKey(after draft: String, by way: Way) -> Int? {
        guard let level, !levelPassed else { return nil }
        guard way == level.way || way == .selection && level == .improve else { return 0 }
        switch level {
        case .sum: return draft == Self.sum ? 2 : 1
        case .emoji: return draft == Self.emojiName ? 2 : 1
        case .clipboard: return 1
        case .chinese: return 2
        case .improve: return way == .answer ? 4 : draft == Command.improve.name ? 3 : 2
        }
    }
}

extension StartGame.Level {
    public var way: StartGame.Way {
        switch self {
        case .sum, .emoji: .magicKey
        case .clipboard: .clipboardHistory
        case .chinese: .selection
        case .improve: .answer
        }
    }

    public var keys: [StartGame.Key] {
        switch self {
        case .sum: [.magicKey, .text(StartGame.sum), .enter]
        case .clipboard: [.history, .down, .enter]
        case .chinese: [.selectAll, .magicKey, .enter]
        case .emoji: [.magicKey, .text(StartGame.emojiName), .enter]
        case .improve: [.selectAll, .magicKey, .text(Command.improve.name), .enter, .text("1")]
        }
    }
}

extension Composer {
    public var wordsAfterMagicKey: String? {
        guard isComposing, draftStartsWithTrigger else { return nil }
        return oneAt.map { $0.letters ?? $0.text } ?? String(draft.dropFirst(commandTrigger.count))
    }
}
