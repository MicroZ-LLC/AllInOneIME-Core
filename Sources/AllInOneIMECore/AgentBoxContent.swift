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

        var images: Int {
            switch self {
            case .text: return 0
            case .image: return 1
            case let .holder(parts): return parts.reduce(0) { $0 + $1.images }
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
        let images = Part.holder(parts).images
        return AgentField.isEmpty(value) && images > 0 ? String(repeating: Self.image, count: images) : value
    }

    public static func written(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: lineThatIsOneParagraph)
        return lines.last.map(isShownAsImage) == true ? lines + " " : lines
    }

    static func images(in text: String) -> Int { text.lazy.filter(isShownAsImage).count }

    static func imagesInOrder(_ shown: String, in written: String) -> Bool {
        var left = written.filter(isShownAsImage)[...]
        return shown.lazy.filter(isShownAsImage).allSatisfy { seen in
            guard let next = left.firstIndex(where: { $0 == seen || String(seen) == image }) else { return false }
            left = left[left.index(after: next)...]
            return true
        }
    }

    static func isShownAsImage(_ character: Character) -> Bool {
        String(character) == image || character.unicodeScalars.contains { $0.properties.isEmoji && !$0.isASCII || $0 == "\u{20E3}" }
    }
}
