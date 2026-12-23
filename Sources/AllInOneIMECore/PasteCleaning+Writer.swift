import Foundation

extension PasteCleaning {
    struct Writer {
        let marks: Bool
        let tracking: Bool
        var lines: [[UInt8]] = []
        var marked = false
        private var titles: [(line: Int, stripped: [UInt8])] = []

        init(marks: Bool, tracking: Bool) {
            self.marks = marks
            self.tracking = tracking
        }

        mutating func fence(_ line: ArraySlice<UInt8>) {
            if marks {
                marked = true
            } else {
                lines.append(Array(line))
            }
        }

        mutating func text(_ line: ArraySlice<UInt8>, endsBlock: Bool) {
            let heading = marks ? Self.heading(line) : nil
            guard let heading else { return lines.append(inline(line)) }
            if heading.level > 1 || endsBlock {
                marked = true
                lines.append(inline(heading.title))
            } else {
                let stripped = inline(heading.title)
                titles.append((lines.count, stripped))
                lines.append(inline(line))
            }
        }

        mutating func finished() -> [UInt8] {
            if marked {
                for title in titles { lines[title.line] = title.stripped }
            }
            return Array(lines.joined(separator: [0x0A]))
        }

        private mutating func inline(_ line: ArraySlice<UInt8>) -> [UInt8] {
            var scan = Inline(Array(line), marks: marks, tracking: tracking)
            let output = scan.rewritten()
            if scan.marked { marked = true }
            return output
        }

        private static func heading(_ line: ArraySlice<UInt8>) -> (level: Int, title: ArraySlice<UInt8>)? {
            let indent = line.prefix(while: { $0 == 0x20 }).count
            let start = line.dropFirst(indent)
            let level = start.prefix(while: { $0 == 0x23 }).count
            var title = start.dropFirst(level)
            guard indent <= 3, (1...6).contains(level), title.first == 0x20 || title.first == 0x09 else { return nil }
            title = title.drop(while: { $0 == 0x20 || $0 == 0x09 })
            let ending: [UInt8] = title.last == 0x0D ? [0x0D] : []
            var body = title.dropLast(ending.count)
            while body.last == 0x20 { body = body.dropLast() }
            var closing = body
            while closing.last == 0x23 { closing = closing.dropLast() }
            if closing.last == 0x20 {
                while closing.last == 0x20 { closing = closing.dropLast() }
                body = closing
            }
            guard !body.isEmpty else { return nil }
            return (level, ArraySlice(Array(body) + ending))
        }
    }
}
