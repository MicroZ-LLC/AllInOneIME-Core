import Foundation

public struct Homophone: Equatable, Sendable {
    public var text: String
    public var spelling: [String]

    public init(text: String, spelling: [String]) {
        self.text = text
        self.spelling = spelling
    }

    public var shownSpelling: String { HanReadings.own(spelling, of: text).joined(separator: " ") }
}

public enum ReselectRow: Equatable, Sendable {
    case homophone(Homophone)
    case more
    case words
    case characters
    case piece(Int, String)
    case putBack(String)

    var id: String {
        switch self {
        case let .homophone(found): return "homophone:" + found.text + found.shownSpelling
        case .more: return "moreHomophones"
        case .words: return "reselectWords"
        case .characters: return "reselectCharacters"
        case let .piece(index, _): return "piece:\(index)"
        case .putBack: return "putBack"
        }
    }
}

public struct Reselection {
    static let shownFirst = 4

    enum Step: Equatable {
        case all
        case pieces
        case piece(Int)
    }

    public var homophones: (_ word: String, _ near: Bool) -> [Homophone] = { _, _ in [] }
    public var learn: ([Homophone]) -> Void = { _ in }
    public var isOn: () -> Bool = { false }
    var step: Step?
    var pieces: [String] = []
    var picked: [Int: Homophone] = [:]
    private var read: (word: String, near: Bool, found: [Homophone])?

    public init() {}

    var changed: String { pieces.indices.map { picked[$0]?.text ?? pieces[$0] }.joined() }

    mutating func reset() {
        (step, pieces, picked, read) = (nil, [], [:], nil)
    }

    mutating func found(for word: String, near: Bool) -> [Homophone] {
        if let read, read.word == word, read.near == near { return read.found }
        let found = homophones(word, near)
        read = (word, near, found)
        return found
    }
}
