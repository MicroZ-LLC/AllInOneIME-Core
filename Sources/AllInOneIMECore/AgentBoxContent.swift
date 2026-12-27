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
            case .image: return String(AgentBoxContent.image)
            case let .holder(parts): return parts.map(\.shown).joined()
            }
        }
    }

    public enum Kind: Equatable, Sendable { case text(String), image, holder }

    static let mostParts = 1000
    static let image: Character = "\u{FFFC}"
    private static let lineThatIsOneParagraph = "\u{2028}"

    public let parts: [Part]

    init(parts: [Part]) { self.parts = parts }

    public init?<Element>(of box: Element, kind: (Element) -> Kind?, inside: (Element) -> [Element]?) {
        var left = Self.mostParts
        guard let parts = Self.parts(of: box, left: &left, kind: kind, inside: inside) else { return nil }
        self.init(parts: parts)
    }

    private static func parts<Element>(
        of holder: Element, left: inout Int, kind: (Element) -> Kind?,
        inside: (Element) -> [Element]?
    ) -> [Part]? {
        guard let elements = inside(holder), elements.count <= left else { return nil }
        left -= elements.count
        var parts: [Part] = []
        for element in elements {
            switch kind(element) {
            case nil: return nil
            case let .text(text): parts.append(.text(text))
            case .image: parts.append(.image)
            case .holder:
                guard let held = Self.parts(of: element, left: &left, kind: kind, inside: inside) else { return nil }
                parts.append(.holder(held))
            }
        }
        return parts
    }

    public var end: Int? { parts.isEmpty ? nil : Part.holder(parts).caretStops }

    public func told(_ value: String) -> String {
        let lines = parts.map(\.shown).joined(separator: "\n")
        if Self.showsNoWords(value), !AgentField.isEmpty(lines) { return lines }
        guard lines.contains(Self.image) else { return value }
        let (named, shown) = (Array(value).filter(Self.isNamed), Array(lines).filter(Self.isShownAsImage))
        if lines.filter(Self.isLetter) == value.filter(Self.isLetter) {
            if named == shown.filter(Self.isNamed) { return lines }
            if named.count == shown.count { return Self.naming(lines, named) }
        }
        return value + shown.filter { $0 == Self.image }
    }

    private static func naming(_ lines: String, _ pictures: [Character]) -> String {
        var left = pictures[...]
        return String(lines.map { isShownAsImage($0) ? left.popFirst() ?? $0 : $0 })
    }

    private static func isNamed(_ character: Character) -> Bool { isShownAsImage(character) && character != image }

    public static func isLeftOut(of value: String) -> Bool { showsNoWords(value) || value.contains(where: \.isNewline) }

    static func showsNoWords(_ value: String) -> Bool { value.allSatisfy { $0.isWhitespace || AgentField.isEmpty(String($0)) } }

    public static func written(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: lineThatIsOneParagraph)
        return lines.last.map(isShownAsImage) == true ? lines + " " : lines
    }

    private static func isLetter(_ character: Character) -> Bool {
        !character.isWhitespace && !isShownAsImage(character) && !AgentField.isEmpty(String(character))
    }

    static func isShownAsImage(_ character: Character) -> Bool {
        character == image
            || !AgentBoxLine.bullets.contains(character)
                && character.unicodeScalars.contains { $0.properties.isEmoji && !$0.isASCII || $0 == "\u{20E3}" }
    }
}
