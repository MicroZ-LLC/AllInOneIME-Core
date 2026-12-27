import Foundation

extension QuestionChat.Drafts {
    struct Fence: Equatable {
        var length: Int
        var info: String
    }

    static func fence(_ line: String) -> Fence? {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let length = line.prefix { $0 == "`" }.count
        guard length >= 3 else { return nil }
        return Fence(length: length, info: line.dropFirst(length).trimmingCharacters(in: .whitespaces).lowercased())
    }

    static func fenceLength(around lines: [String]) -> Int {
        max(3, (lines.compactMap { fence($0)?.length }.max() ?? 0) + 1)
    }

    struct Scanner {
        enum Place: Equatable {
            case answer
            case code(Int)
            case block(Int)
            case nested(block: Int, code: Int)
        }

        enum Kind: Equatable {
            case answer
            case opening, closing
            case version, codeFence, separator
        }

        private(set) var place = Place.answer

        var inCode: Bool {
            if case .nested = place { return true }
            return false
        }

        static func reading(_ lines: some Sequence<String>) -> Scanner {
            var scanner = Scanner()
            for line in lines { _ = scanner.read(line) }
            return scanner
        }

        mutating func read(_ line: String) -> Kind {
            let fence = QuestionChat.Drafts.fence(line), bare = fence?.info.isEmpty == true
            switch place {
            case .answer:
                guard let fence else { return .answer }
                let opens = fence.info == QuestionChat.Drafts.tag
                place = opens ? .block(fence.length) : .code(fence.length)
                return opens ? .opening : .answer
            case let .code(length):
                if let fence, bare, fence.length >= length { place = .answer }
                return .answer
            case let .block(length):
                guard let fence else {
                    let separates = line.trimmingCharacters(in: .whitespacesAndNewlines) == QuestionChat.Drafts.separator
                    return separates ? .separator : .version
                }
                if bare, fence.length >= length {
                    place = .answer
                    return .closing
                }
                place = .nested(block: length, code: fence.length)
                return .codeFence
            case let .nested(block, code):
                guard let fence, bare, fence.length >= code else { return .version }
                place = .block(block)
                return .codeFence
            }
        }

        func mayChange(_ line: String) -> Bool {
            let line = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let ticks = line.prefix { $0 == "`" }.count, rest = line.dropFirst(ticks)
            guard !line.isEmpty, !rest.isEmpty else { return !line.isEmpty }
            switch place {
            case .answer: return ticks >= 3 && QuestionChat.Drafts.tag.hasPrefix(rest.trimmingCharacters(in: .whitespaces))
            case .block: return QuestionChat.Drafts.separator.hasPrefix(line)
            case .code, .nested: return false
            }
        }

        var closingFences: [String] {
            switch place {
            case .answer, .code: return []
            case let .block(length): return [String(repeating: "`", count: length)]
            case let .nested(block, code): return [String(repeating: "`", count: code), String(repeating: "`", count: block)]
            }
        }
    }

    struct Block {
        var start: Int
        var end: Int?
        var versions: [String] = []
        var lastSeparator: Int?
        var finished = 0
        var body: [Line] = []

        mutating func divide(limit: Int) {
            guard lastSeparator == nil, let division = QuestionChat.Drafts.division(of: body, limit: limit) else { return }
            (versions, lastSeparator, finished) = (division.versions, division.lastSeparator, division.finished)
        }
    }

    static func scan(_ lines: [String], limit: Int = limit, complete: Bool = false) -> (blocks: [Block], end: Scanner.Place) {
        var scanner = Scanner(), blocks: [Block] = [], block: Block?, current: [String] = []
        func endVersion() {
            let version = trimmed(current[...])
            if !version.isEmpty { block?.versions.append(version) }
            current = []
        }
        func endBlock(divided: Bool) {
            endVersion()
            if divided { block?.divide(limit: limit) }
            if let block { blocks.append(block) }
            block = nil
        }
        for (index, line) in lines.enumerated() {
            switch scanner.read(line) {
            case .answer, .codeFence:
                continue
            case .opening:
                block = Block(start: index)
            case .version:
                current.append(line)
                block?.body.append(Line(index: index, text: line, inCode: scanner.inCode))
            case .separator:
                endVersion()
                let finished = block?.versions.count ?? 0
                block?.lastSeparator = index
                block?.finished = finished
            case .closing:
                block?.end = index
                endBlock(divided: true)
            }
        }
        endBlock(divided: complete)
        for index in blocks.indices { blocks[index].versions = Array(blocks[index].versions.prefix(limit)) }
        return (blocks, scanner.place)
    }

    static func unfenced(_ lines: [String], limit: Int = limit, complete: Bool) -> Block {
        scan([opening(around: lines)] + lines, limit: limit, complete: complete).blocks.first ?? Block(start: 0)
    }

    static func opening(around lines: [String]) -> String {
        String(repeating: "`", count: fenceLength(around: lines)) + tag
    }

    static func lastMayChange(_ lines: [String], unfenced: Bool) -> Bool {
        guard let last = lines.last else { return false }
        let before = Array(lines.dropLast())
        if Scanner.reading(before).mayChange(last) { return true }
        guard unfenced, scan(before).blocks.isEmpty else { return false }
        return Scanner.reading([opening(around: lines)] + before).mayChange(last)
    }

    static func settled(_ lines: [String], complete: Bool, unfenced: Bool = false) -> [String] {
        guard !complete, lastMayChange(lines, unfenced: unfenced) else { return lines }
        var settled = Array(lines.dropLast())
        while settled.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { settled.removeLast() }
        return settled
    }

    static func blockLines(_ lines: [String], complete: Bool, unfenced: Bool = false) -> Set<Int> {
        let blocks = scan(lines).blocks
        if unfenced, blocks.isEmpty { return Set(lines.indices) }
        return blocks.reduce(into: Set<Int>()) { kept, block in
            guard let end = block.end ?? (complete ? nil : lines.count - 1) else { return }
            kept.formUnion(block.start...end)
        }
    }

    static func written(_ version: String) -> String {
        let lines = Self.lines(version)
        let plain =
            lines.allSatisfy { fence($0) == nil && !AnswerLines.isSeparator($0) }
            && lines.filter { AnswerLines.labelValue($0) != nil }.count < 2
        guard !plain else { return version }
        let fence = String(repeating: "`", count: fenceLength(around: lines))
        return "\(fence)text\n\(version)\n\(fence)"
    }
}
