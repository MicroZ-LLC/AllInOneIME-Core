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
        guard !value.contains(Self.image) else { return value }
        return Self.put(Self.images(in: shown).filter { $0.image == Self.image }.map(\.lettersBefore), in: value)
    }

    private static func put(_ places: [Int], in value: String) -> String {
        var (told, letters, breaksForImages, left) = ("", 0, 0, places[...])
        for character in value {
            let here = left.prefix { $0 == letters }.count
            told += String(repeating: image, count: here)
            (left, breaksForImages) = (left.dropFirst(here), breaksForImages + here)
            if character.isNewline, breaksForImages > 0 {
                breaksForImages -= 1
                continue
            }
            told.append(character)
            if isLetter(character) { (letters, breaksForImages) = (letters + 1, 0) }
        }
        return told + String(repeating: image, count: left.count)
    }

    public static func isLeftOut(of value: String) -> Bool { showsNoWords(value) || value.contains(where: \.isNewline) }

    private static func showsNoWords(_ value: String) -> Bool { value.allSatisfy { $0.isWhitespace || AgentField.isEmpty(String($0)) } }

    public static func written(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: lineThatIsOneParagraph)
        return lines.last.map(isShownAsImage) == true ? lines + " " : lines
    }

    private static func images(in text: String) -> [(lettersBefore: Int, image: String)] {
        var letters = 0
        return text.compactMap { character in
            letters += isLetter(character) ? 1 : 0
            return isShownAsImage(character) ? (letters, AgentField.visible(String(character))) : nil
        }
    }

    static func hasImages(of written: String, in shown: String) -> Bool {
        let (ours, there) = (images(in: written), images(in: shown))
        return there.count == ours.count && zip(there, ours).allSatisfy { seen, own in
            seen.lettersBefore == own.lettersBefore && (seen.image == image || seen.image == own.image)
        }
    }

    private static func isLetter(_ character: Character) -> Bool {
        !character.isWhitespace && !isShownAsImage(character) && !AgentField.isEmpty(String(character))
    }

    static func isShownAsImage(_ character: Character) -> Bool {
        String(character) == image || character.unicodeScalars.contains { $0.properties.isEmoji && !$0.isASCII || $0 == "\u{20E3}" }
    }
}
