import Foundation

public struct AgentBoxContent: Equatable, Sendable {
    public indirect enum Part: Equatable, Sendable {
        case text(String), image, holder([Part])

        var caretStops: Int {
            switch self {
            case let .text(text): return text.utf16.count
            case .image: return 0
            case let .holder(parts): return parts.isEmpty ? 1 : parts.reduce(0) { $0 + $1.caretStops }
            }
        }

        var shown: String {
            switch self {
            case let .text(text): return text
            case .image: return AgentBoxContent.image
            case let .holder(parts): return parts.map(\.shown).joined()
            }
        }
    }

    public static let mostParts = 1000
    static let image = "\u{FFFC}"
    private static let lineThatIsOneParagraph = "\u{2028}"

    public let parts: [Part]

    public init(parts: [Part]) { self.parts = parts }

    public var end: Int? { parts.isEmpty ? nil : Part.holder(parts).caretStops }

    public func told(_ value: String) -> String {
        let shown = Part.holder(parts).shown
        if Self.showsNoWords(value), !AgentField.isEmpty(shown) { return shown }
        let left = Self.placeholders(in: shown) - Self.placeholders(in: value)
        return value + String(repeating: Self.image, count: max(0, left))
    }

    public static func isLeftOut(of value: String) -> Bool { showsNoWords(value) || value.contains(where: \.isNewline) }

    private static func showsNoWords(_ value: String) -> Bool { value.allSatisfy { $0.isWhitespace || AgentField.isEmpty(String($0)) } }

    private static func placeholders(in text: String) -> Int { text.lazy.filter { String($0) == image }.count }

    public static func written(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: lineThatIsOneParagraph)
        return lines.last.map(isShownAsImage) == true ? lines + " " : lines
    }

    private static func images(in text: String) -> [String] {
        text.filter(isShownAsImage).map { AgentField.visible(String($0)) }
    }

    static func hasImages(of written: String, in shown: String) -> Bool {
        let (ours, there) = (images(in: written), images(in: shown))
        var left = ours[...]
        return there.count == ours.count && there.lazy.filter { $0 != image }.allSatisfy { seen in
            guard let next = left.firstIndex(of: seen) else { return false }
            left = left[left.index(after: next)...]
            return true
        }
    }

    static func isShownAsImage(_ character: Character) -> Bool {
        String(character) == image || character.unicodeScalars.contains { $0.properties.isEmoji && !$0.isASCII || $0 == "\u{20E3}" }
    }
}
