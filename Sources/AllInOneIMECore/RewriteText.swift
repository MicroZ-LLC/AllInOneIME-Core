import Foundation

struct RewriteText {
    let original: [Character]
    private(set) var masked: [Character]

    init(_ text: String) {
        original = Array(text)
        masked = Self.normalized(text)
    }

    static func normalized(_ text: String) -> [Character] {
        text.map { character in
            guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return character }
            if scalar.value == 0x3000 { return " " }
            guard (0xFF01...0xFF5E).contains(scalar.value), let plain = Unicode.Scalar(scalar.value - 0xFEE0) else { return character }
            return Character(plain)
        }
    }

    struct Match {
        var range: Range<Int>
        var groups: [String?]
    }

    func matches(_ regex: NSRegularExpression) -> [Match] {
        let text = String(masked)
        let places = offsets(in: text)
        return regex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).map { match in
            Match(
                range: places.characters(match.range),
                groups: (0..<match.numberOfRanges).map { group in
                    Range(match.range(at: group), in: text).map { String(text[$0]) }
                })
        }
    }

    struct Offsets {
        var starts: [Int]

        func character(at utf16: Int) -> Int {
            var low = 0, high = starts.count - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if starts[middle] <= utf16 { low = middle } else { high = middle - 1 }
            }
            return low
        }

        func characters(_ range: NSRange) -> Range<Int> {
            let start = character(at: range.location), last = character(at: range.location + max(range.length, 1) - 1)
            return start..<last + 1
        }
    }

    func offsets(in text: String) -> Offsets {
        var starts: [Int] = [], at = 0
        starts.reserveCapacity(text.utf16.count)
        for character in text {
            starts.append(at)
            at += character.utf16.count
        }
        return Offsets(starts: starts + [at])
    }

    func written(_ range: Range<Int>) -> String { String(original[range]) }

    mutating func mask(_ range: Range<Int>) {
        masked.replaceSubrange(range, with: repeatElement("|", count: range.count))
    }
}
