import Foundation

public struct EngineCandidate: Equatable, Sendable {
    public var label: String
    public var text: String
    public var comment: String

    public init(label: String, text: String, comment: String = "") {
        self.label = label
        self.text = text
        self.comment = comment
    }
}

public struct EngineSnapshot: Equatable, Sendable {
    public var isComposing: Bool
    public var preedit: String
    public var cursor: Int
    public var candidates: [EngineCandidate]
    public var highlighted: Int
    public var pageNumber: Int
    public var isLastPage: Bool
    public var isAsciiMode: Bool

    public init(
        isComposing: Bool = false, preedit: String = "", cursor: Int = 0,
        candidates: [EngineCandidate] = [], highlighted: Int = 0,
        pageNumber: Int = 0, isLastPage: Bool = true, isAsciiMode: Bool = false
    ) {
        self.isComposing = isComposing
        self.preedit = preedit
        self.cursor = cursor
        self.candidates = candidates
        self.highlighted = highlighted
        self.pageNumber = pageNumber
        self.isLastPage = isLastPage
        self.isAsciiMode = isAsciiMode
    }

    public static let empty = EngineSnapshot()

    public var caretInside: Bool { cursor > 0 && cursor < preedit.count }
}

public protocol PinyinEngine: AnyObject {
    func processKey(_ keycode: Int32, mask: Int32) -> Bool
    func type(_ letters: String)
    func takeCommit() -> String?
    func snapshot() -> EngineSnapshot
    func selectCandidate(onPage index: Int) -> Bool
    func deleteCandidate(onPage index: Int) -> Bool
    func setRemovedCandidates(_ texts: [String])
    func commitComposition() -> String?
    var rawInput: String { get }
    func apart(_ text: String) -> String
    func clearComposition()
    func setAsciiMode(_ on: Bool)
    var language: Language { get }
    func selectSchema(_ id: String) -> Bool
    func placeCaret(atLetter letter: Int) -> Bool
    func candidatePage(_ number: Int) -> EngineSnapshot?
    func forgetTypedDigit()
    func otherWordPicked(_ text: String)
}

extension PinyinEngine {
    public func type(_ letters: String) {
        for letter in letters.utf8 { _ = processKey(Int32(letter), mask: 0) }
    }
    public var language: Language { .chinese }
    public func apart(_ text: String) -> String { text }
    public func placeCaret(atLetter letter: Int) -> Bool { false }
    public func deleteCandidate(onPage index: Int) -> Bool { false }
    public func setRemovedCandidates(_ texts: [String]) {}
    public func selectSchema(_ id: String) -> Bool { false }
    public func candidatePage(_ number: Int) -> EngineSnapshot? { nil }
    public func forgetTypedDigit() {}
    public func otherWordPicked(_ text: String) {}
}

extension String {
    public var containsHan: Bool {
        unicodeScalars.contains { $0.properties.isIdeographic }
    }

    public var wordingKey: String {
        var scalars = String.UnicodeScalarView()
        for scalar in unicodeScalars {
            switch scalar.properties.generalCategory {
            case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
                .initialPunctuation, .finalPunctuation, .otherPunctuation,
                .spaceSeparator, .lineSeparator, .paragraphSeparator, .control, .format:
                continue
            default:
                scalars.append(scalar)
            }
        }
        return String(scalars).lowercased()
    }
}
