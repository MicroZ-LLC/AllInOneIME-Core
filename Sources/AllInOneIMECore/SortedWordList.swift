import Foundation

struct SortedWordList: Sendable {
    private let lines: Data

    init(lines: Data) {
        self.lines = lines
    }

    init(contentsOf url: URL?) {
        self.init(lines: url.flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) } ?? Data())
    }

    func contains(_ word: String) -> Bool {
        var key = word
        return !key.isEmpty && key.withUTF8 { key in lines.withUnsafeBytes { Self.search(key, in: $0) } }
    }

    var isEmpty: Bool { lines.isEmpty }

    var count: Int {
        lines.withUnsafeBytes { bytes in
            let ended = bytes.reduce(0) { $1 == Self.newline ? $0 + 1 : $0 }
            return bytes.last == nil || bytes.last == Self.newline ? ended : ended + 1
        }
    }

    var words: [String] {
        lines.split(separator: Self.newline).map { String(decoding: $0, as: UTF8.self) }
    }

    private static let newline = UInt8(ascii: "\n")

    private static func search(_ key: UnsafeBufferPointer<UInt8>, in bytes: UnsafeRawBufferPointer) -> Bool {
        var low = 0
        var high = bytes.count
        while low < high {
            var start = (low + high) / 2
            while start > low && bytes[start - 1] != newline { start -= 1 }
            var end = start
            while end < high && bytes[end] != newline { end += 1 }
            switch compare(key, UnsafeRawBufferPointer(rebasing: bytes[start..<end])) {
            case 0: return true
            case ..<0: high = start
            default: low = end + 1
            }
        }
        return false
    }

    private static func compare(_ key: UnsafeBufferPointer<UInt8>, _ line: UnsafeRawBufferPointer) -> Int {
        for (left, right) in zip(key, line) where left != right {
            return Int(left) - Int(right)
        }
        return key.count - line.count
    }
}
