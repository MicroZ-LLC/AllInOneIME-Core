import Foundation

public enum PasteCleaning {
    public enum Kind: Equatable, Sendable { case formatting, tracking }

    public struct Cleaned: Equatable, Sendable {
        public var text: String
        public var kind: Kind
    }

    public static func cleaned(_ text: String) -> Cleaned? {
        let result = rewritten(text, marks: true, tracking: true)
        guard result.text != text, result.text.contains(where: { !$0.isWhitespace }) else { return nil }
        return Cleaned(text: result.text, kind: result.marked ? .formatting : .tracking)
    }

    public static func withoutMarkdown(_ text: String) -> String { rewritten(text, marks: true, tracking: false).text }

    public static func withoutTracking(_ text: String) -> String { rewritten(text, marks: false, tracking: true).text }

    static func isCode(_ text: String) -> Bool { isCode(Lines(Array(text.utf8))) }

    private static func rewritten(_ text: String, marks: Bool, tracking: Bool) -> (text: String, marked: Bool) {
        let bytes = Array(text.utf8)
        guard mayChange(bytes) else { return (text, false) }
        let lines = Lines(bytes)
        guard !isCode(lines) else { return (text, false) }
        var writer = Writer(marks: marks, tracking: tracking)
        for (index, line) in lines.all.enumerated() {
            switch line.role {
            case .fence: writer.fence(line.bytes)
            case .code: writer.lines.append(Array(line.bytes))
            case .text: writer.text(line.bytes, endsBlock: lines.blank(after: index))
            }
        }
        let output = writer.finished()
        return (String(decoding: output, as: UTF8.self), writer.marked)
    }

    private static func mayChange(_ bytes: [UInt8]) -> Bool {
        var colon = false
        for byte in bytes {
            switch byte {
            case 0x2A, 0x5F, 0x7E, 0x23, 0x60, 0x5B: return true
            case 0x3A: colon = true
            default: break
            }
        }
        return colon
    }
}
