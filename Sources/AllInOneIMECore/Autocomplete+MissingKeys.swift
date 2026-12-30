import Foundation

extension Autocomplete.Typed {
    private static let mostMissing = 3
    private static let compared = 5
    private static let spaces = " \u{A0}\u{3000}"

    init(_ text: String) {
        self.init()
        add(text)
    }

    func addedWhereMissing(to told: String) -> String? {
        let typed = Self.plain(text.suffix(Self.compared + Self.mostMissing)), end = Self.plain(told.suffix(Self.compared))
        let missing = (0...Self.mostMissing).first {
            typed.count >= 2 * $0 && end.hasSuffix(typed.dropLast($0).suffix(Self.compared))
        }
        if let missing { return told + text.suffix(missing) }
        let typedSpaces = text.reversed().prefix { Self.spaces.contains($0) }
        guard !typedSpaces.isEmpty, let last = told.last, !last.isWhitespace else { return nil }
        return told + String(typedSpaces.reversed())
    }

    private static func plain(_ text: Substring) -> String {
        String(text.map { spaces.contains($0) ? " " : $0 }).lowercased()
    }
}
