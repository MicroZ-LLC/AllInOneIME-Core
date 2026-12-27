import Foundation

extension Redaction {
    struct Folded {
        let text: String
        private let starts: [Int], ends: [Int]

        init(_ original: String, keepsInvisible: Bool = false) {
            var text = "", starts: [Int] = [], ends: [Int] = [], at = 0
            for character in original {
                let length = String(character).utf16.count
                let folded = character.isASCII ? String(character) : Self.folded(character, keepsInvisible: keepsInvisible)
                for _ in folded.utf16 {
                    starts.append(at)
                    ends.append(at + length)
                }
                text += folded
                at += length
            }
            (self.text, self.starts, self.ends) = (text, starts, ends)
        }

        private static func folded(_ character: Character, keepsInvisible: Bool) -> String {
            let scalars = character.unicodeScalars.filter { keepsInvisible || !isInvisible($0) }
            return String(String.UnicodeScalarView(scalars)).precomposedStringWithCompatibilityMapping
        }

        private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
            !scalar.isASCII && scalar.properties.isDefaultIgnorableCodePoint
        }

        static func hasInvisible(_ text: String) -> Bool { text.unicodeScalars.contains(where: isInvisible) }

        static func forms(_ word: String) -> [String] {
            let kept = Folded(word, keepsInvisible: true).text
            return hasInvisible(word) ? [kept, Folded(word).text] : [kept]
        }

        func original(_ range: NSRange) -> NSRange {
            guard range.length > 0, NSMaxRange(range) <= starts.count else { return range }
            let start = starts[range.location]
            return NSRange(location: start, length: ends[NSMaxRange(range) - 1] - start)
        }
    }

    static func search(_ text: String, settings: RedactionSettings) -> [Found] {
        let found = search(in: Folded(text, keepsInvisible: true), settings: settings)
        guard Folded.hasInvisible(text) else { return found }
        let bare = search(in: Folded(text), settings: settings)
        return merged((found + bare).sorted { ($0.range.location, -$0.range.length) < ($1.range.location, -$1.range.length) })
    }
}
