import Foundation

extension PasteCleaning {
    struct Inline {
        private struct Run {
            var start: Int
            var remaining: Int
            var mark: UInt8
            var opensInWord: Bool
        }

        private static let openerDepth = 32
        private static let linkReach = 2000

        let bytes: [UInt8]
        let marks: Bool
        let tracking: Bool
        var marked = false
        private var output: [UInt8] = []
        private var openers: [Run] = []
        private var removed: [Range<Int>] = []
        private var unclosedTicks: Set<Int> = []
        private var link: (end: Int, resume: Int, tail: [UInt8])?
        private var brackets: [Int: Int]?

        init(_ bytes: [UInt8], marks: Bool, tracking: Bool) {
            self.bytes = bytes
            self.marks = marks
            self.tracking = tracking
        }

        mutating func rewritten() -> [UInt8] {
            let isRule = bytes.allSatisfy { $0 == 0x2A || $0 == 0x5F || $0 == 0x7E || $0 == 0x20 || $0 == 0x0D }
            if isRule { return bytes }
            output.reserveCapacity(bytes.count)
            var at = 0
            while at < bytes.count {
                if let link, at == link.end {
                    output += link.tail
                    at = link.resume
                    self.link = nil
                    continue
                }
                at = step(at)
            }
            return withoutRemoved()
        }

        private mutating func step(_ at: Int) -> Int {
            let byte = bytes[at]
            switch byte {
            case 0x5C where at + 1 < bytes.count:
                output += bytes[at...at + 1]
                return at + 2
            case 0x60: return ticks(at)
            case 0x3A: return address(at)
            case 0x2A where marks, 0x5F where marks, 0x7E where marks: return run(at)
            case 0x21 where marks, 0x5B where marks: return linked(at)
            default:
                output.append(byte)
                return at + 1
            }
        }

        private func length(of mark: UInt8, at: Int) -> Int {
            var end = at
            while end < bytes.count, bytes[end] == mark { end += 1 }
            return end - at
        }

        private mutating func ticks(_ at: Int) -> Int {
            let count = length(of: 0x60, at: at)
            if let close = closingTicks(after: at + count, count: count) { return code(at + count..<close, ticks: count) }
            output += bytes[at..<at + count]
            return at + count
        }

        private mutating func closingTicks(after start: Int, count: Int) -> Int? {
            var close = start
            while !unclosedTicks.contains(count), close < bytes.count {
                guard bytes[close] == 0x60 else {
                    close += 1
                    continue
                }
                let found = length(of: 0x60, at: close)
                if found == count { return close }
                close += found
            }
            unclosedTicks.insert(count)
            return nil
        }

        private mutating func code(_ content: Range<Int>, ticks: Int) -> Int {
            let end = content.upperBound + ticks
            guard marks else {
                output += bytes[content.lowerBound - ticks..<end]
                return end
            }
            var inner = bytes[content]
            if inner.count > 1, inner.first == 0x20, inner.last == 0x20, inner.contains(where: { $0 != 0x20 }) {
                inner = inner.dropFirst().dropLast()
            }
            output += inner
            marked = true
            return end
        }

        private mutating func address(_ at: Int) -> Int {
            guard let found = PasteCleaning.address(in: bytes, colon: at, limit: link?.end ?? bytes.count) else {
                output.append(bytes[at])
                return at + 1
            }
            let scheme = at - found.lowerBound
            guard output.count >= scheme else {
                output.append(bytes[at])
                return at + 1
            }
            output.removeLast(scheme)
            output += cleanedAddress(bytes[found])
            return found.upperBound
        }

        private func cleanedAddress(_ address: ArraySlice<UInt8>) -> [UInt8] {
            tracking ? PasteCleaning.withoutTrackedParameters(address) : Array(address)
        }

        private mutating func run(_ at: Int) -> Int {
            let mark = bytes[at], count = length(of: mark, at: at)
            let end = at + count
            let start = output.count
            output += bytes[at..<end]
            let before = Neighbour(scalarBefore: at, in: bytes), after = Neighbour(scalarAt: end, in: bytes)
            guard mark == 0x7E ? count == 2 : count <= 3, !(before.isSlash && (after.isSlash || after.scalar == ".")),
                !(before.isDigit && after.isDigit)
            else { return end }
            let canClose = !before.isSpace && (!before.isPunctuation || after.isEdge)
            let canOpen = !after.isSpace && (!after.isPunctuation || before.isEdge)
            var run = Run(start: start, remaining: count, mark: mark, opensInWord: before.isWord)
            if canClose { close(&run, inWord: after.isWord) }
            if canOpen, run.remaining > 0 { openers.append(run) }
            return end
        }

        private mutating func close(_ closer: inout Run, inWord: Bool) {
            var index = openers.count - 1
            while closer.remaining > 0, index >= 0, index >= openers.count - Self.openerDepth {
                let opener = openers[index]
                let fits =
                    opener.mark == closer.mark
                    && (opener.remaining == closer.remaining || opener.remaining == 3 || closer.remaining == 3)
                let used = min(opener.remaining, closer.remaining, 2)
                let needsEdges = closer.mark == 0x5F || used == 1
                guard fits, !(needsEdges && (opener.opensInWord || inWord)) else {
                    index -= 1
                    continue
                }
                let openerEnd = opener.start + opener.remaining
                removed.append(openerEnd - used..<openerEnd)
                removed.append(closer.start..<closer.start + used)
                marked = true
                closer.start += used
                closer.remaining -= used
                openers[index].remaining -= used
                openers.removeSubrange((openers[index].remaining > 0 ? index + 1 : index)...)
                index = openers.count - 1
            }
        }

        private mutating func linked(_ at: Int) -> Int {
            let image = bytes[at] == 0x21
            let open = image ? at + 1 : at
            guard link == nil, open < bytes.count, bytes[open] == 0x5B, image || !followsWord(at),
                let close = closingBracket(open), let target = destination(close + 1), !isCrossed(open + 1..<close)
            else {
                output.append(bytes[at])
                return at + 1
            }
            let address = cleanedAddress(target.address)
            let label = bytes[open + 1..<close]
            marked = true
            if label.isEmpty || Self.isSame(label, target.address) {
                output += address
                return target.end
            }
            link = (close, target.end, Array(" (".utf8) + address + Array(")".utf8))
            return open + 1
        }

        private func followsWord(_ at: Int) -> Bool {
            at > 0 && (PasteCleaning.isASCIIWord(bytes[at - 1]) || [0x5F, 0x5D].contains(bytes[at - 1]))
        }

        private static func isSame(_ label: ArraySlice<UInt8>, _ address: ArraySlice<UInt8>) -> Bool {
            func bare(_ text: ArraySlice<UInt8>) -> ArraySlice<UInt8> { text.last == 0x2F ? text.dropLast() : text }
            return bare(label).elementsEqual(bare(address))
        }

        private mutating func isCrossed(_ label: Range<Int>) -> Bool {
            var at = label.lowerBound
            while at < label.upperBound {
                switch bytes[at] {
                case 0x5C: at += 2
                case 0x60:
                    let count = length(of: 0x60, at: at)
                    let close = closingTicks(after: at + count, count: count)
                    at = close.map { $0 + count } ?? at + count
                default: at += 1
                }
            }
            return at > label.upperBound
        }

        private mutating func closingBracket(_ open: Int) -> Int? {
            let pairs = brackets ?? Self.pairs(in: bytes)
            brackets = pairs
            guard let close = pairs[open], close - open < Self.linkReach else { return nil }
            return close
        }

        private static func pairs(in bytes: [UInt8]) -> [Int: Int] {
            var opened: [Int] = []
            var pairs: [Int: Int] = [:]
            for (at, byte) in bytes.enumerated() {
                if byte == 0x5B { opened.append(at) }
                if byte == 0x5D, let open = opened.popLast() { pairs[open] = at }
            }
            return pairs
        }

        private func destination(_ open: Int) -> (address: ArraySlice<UInt8>, end: Int)? {
            guard open < bytes.count, bytes[open] == 0x28 else { return nil }
            var depth = 0, space: Int?
            for at in open..<min(bytes.count, open + Self.linkReach) {
                switch bytes[at] {
                case 0x28: depth += 1
                case 0x20 where space == nil: space = at
                case 0x29:
                    depth -= 1
                    guard depth == 0 else { continue }
                    let address = bytes[open + 1..<(space ?? at)]
                    if let space, bytes[space + 1] != 0x22 || bytes[at - 1] != 0x22 { return nil }
                    return Self.isAddress(address) ? (address, at + 1) : nil
                default: break
                }
            }
            return nil
        }

        private static func isAddress(_ address: ArraySlice<UInt8>) -> Bool {
            guard let first = address.first else { return false }
            return first == 0x2F || first == 0x23 || address.contains(0x2E) || address.contains(0x3A)
        }

        private func withoutRemoved() -> [UInt8] {
            guard !removed.isEmpty else { return output }
            var kept: [UInt8] = []
            kept.reserveCapacity(output.count)
            var from = 0
            for range in removed.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                kept += output[from..<range.lowerBound]
                from = range.upperBound
            }
            kept += output[from...]
            return kept
        }
    }

    struct Neighbour {
        let scalar: Unicode.Scalar?

        init(scalarAt index: Int, in bytes: [UInt8]) {
            guard index < bytes.count else {
                scalar = nil
                return
            }
            var end = index + 1
            while end < bytes.count, bytes[end] & 0xC0 == 0x80 { end += 1 }
            scalar = String(decoding: bytes[index..<end], as: UTF8.self).unicodeScalars.first
        }

        init(scalarBefore index: Int, in bytes: [UInt8]) {
            var start = max(index - 1, 0)
            while start > 0, bytes[start] & 0xC0 == 0x80 { start -= 1 }
            self.init(scalarAt: index > 0 ? start : bytes.count, in: bytes)
        }

        var isSpace: Bool { scalar?.properties.isWhitespace ?? true }
        var isSlash: Bool { scalar == "/" }
        var isDigit: Bool { scalar.map { ("0"..."9").contains($0) } ?? false }

        var isChinese: Bool {
            guard let value = scalar?.value else { return false }
            return (0x2E80...0x9FFF).contains(value) || (0xAC00...0xD7AF).contains(value)
                || (0xF900...0xFAFF).contains(value) || value >= 0x20000 && value < 0x40000
        }

        var isPunctuation: Bool {
            guard let scalar else { return false }
            switch scalar.properties.generalCategory {
            case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
                .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
                return true
            default:
                return false
            }
        }

        var isEdge: Bool { isSpace || isPunctuation || isChinese }

        var isWord: Bool {
            guard let scalar, !isChinese else { return false }
            return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
        }
    }
}
