import Foundation

public struct PinyinSelection: Equatable, Sendable {
    public static let maxLetters = 0
    public static let commonPinyin: Set<String> = []
    public let typed: String
    public let syllables: ClosedRange<Int>

    public init?(_ text: String, isEnglish: (String) -> Bool) { nil }

    public func accepts(_ candidate: String) -> Bool { false }

    public static func isEnglish(_ word: String, dictionary: EnglishDictionary?, known: Set<String> = []) -> Bool { false }

    public static func keepingBlanks(of selected: String, around chinese: String) -> String { "" }
}
