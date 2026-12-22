import Foundation

extension AIConfig {
    static func onlyObject(in text: String) -> String? {
        var found: String?
        let bytes = Array(text.utf8)
        for span in braceSpans(bytes) {
            let candidate = String(decoding: bytes[span], as: UTF8.self)
            guard (try? OutsideJSON.object(with: Data(candidate.utf8))) is [String: Any] else { continue }
            if found != nil { return nil }
            found = candidate
        }
        return found
    }

    private static func braceSpans(_ bytes: [UInt8]) -> [ClosedRange<Int>] {
        var open: [Int] = [], spans: [ClosedRange<Int>] = [], quoted = false, escaped = false
        for (index, byte) in bytes.enumerated() {
            if quoted {
                quoted = escaped || (byte != UInt8(ascii: "\"") && byte != UInt8(ascii: "\n"))
                escaped = !escaped && byte == UInt8(ascii: "\\")
            } else if byte == UInt8(ascii: "\"") {
                quoted = !open.isEmpty
            } else if byte == UInt8(ascii: "{") {
                open.append(index)
            } else if byte == UInt8(ascii: "}"), let start = open.popLast() {
                while let last = spans.last, last.lowerBound > start { spans.removeLast() }
                spans.append(start...index)
            }
        }
        return spans
    }
}
