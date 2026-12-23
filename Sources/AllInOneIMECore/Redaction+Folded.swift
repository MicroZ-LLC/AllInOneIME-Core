import Foundation

extension Redaction {
    struct Folded {
        let text: String
        private let starts: [Int], ends: [Int]

        init(_ original: String) {
            var text = "", starts: [Int] = [], ends: [Int] = [], at = 0
            for character in original {
                let length = String(character).utf16.count
                let folded = character.isASCII ? String(character) : Self.visible(character)
                for _ in folded.utf16 {
                    starts.append(at)
                    ends.append(at + length)
                }
                text += folded
                at += length
            }
            (self.text, self.starts, self.ends) = (text, starts, ends)
        }

        private static func visible(_ character: Character) -> String {
            let scalars = character.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }
            return String(String.UnicodeScalarView(scalars)).precomposedStringWithCompatibilityMapping
        }

        func original(_ range: NSRange) -> NSRange {
            guard range.length > 0, NSMaxRange(range) <= starts.count else { return range }
            let start = starts[range.location]
            return NSRange(location: start, length: ends[NSMaxRange(range) - 1] - start)
        }
    }
}
