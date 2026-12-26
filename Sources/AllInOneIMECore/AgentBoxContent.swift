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
        let lines = parts.map(\.shown).joined(separator: "\n")
        if Self.showsNoWords(value), !AgentField.isEmpty(lines) { return lines }
        let images = lines.filter { String($0) == Self.image }
        guard !images.isEmpty else { return value }
        return lines.filter(Self.isLetter) == value.filter(Self.isLetter) ? lines : value + images
    }

    public static func isLeftOut(of value: String) -> Bool { showsNoWords(value) || value.contains(where: \.isNewline) }

    static func showsNoWords(_ value: String) -> Bool { value.allSatisfy { $0.isWhitespace || AgentField.isEmpty(String($0)) } }

    public static func written(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: lineThatIsOneParagraph)
        return lines.last.map(isShownAsImage) == true ? lines + " " : lines
    }

    private struct Image {
        let line: Int
        let lettersBefore: Int
        let image: String
    }

    private static func images(in text: String) -> [Image] {
        var (images, letters): ([Image], Int) = ([], 0)
        let lines = text.split(whereSeparator: \.isNewline).filter { !showsNoWords(String($0)) }
        for (line, words) in lines.enumerated() {
            for character in words {
                if isLetter(character) { letters += 1 }
                guard isShownAsImage(character) else { continue }
                images.append(Image(line: line, lettersBefore: letters, image: AgentField.visible(String(character))))
            }
        }
        return images
    }

    static func hasImages(of written: String, in shown: String) -> Bool {
        let (ours, there) = (images(in: written), images(in: shown))
        return there.count == ours.count && zip(there, ours).allSatisfy { seen, own in
            (seen.line, seen.lettersBefore) == (own.line, own.lettersBefore) && (seen.image == image || seen.image == own.image)
        }
    }

    private static func isLetter(_ character: Character) -> Bool {
        !character.isWhitespace && !isShownAsImage(character) && !AgentField.isEmpty(String(character))
    }

    static func isShownAsImage(_ character: Character) -> Bool {
        String(character) == image || character.unicodeScalars.contains { $0.properties.isEmoji && !$0.isASCII || $0 == "\u{20E3}" }
    }
}
