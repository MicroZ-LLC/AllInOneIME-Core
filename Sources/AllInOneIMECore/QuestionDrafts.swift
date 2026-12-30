import Foundation

extension QuestionChat {
    public enum Drafts {
        public static let tag = "drafts"
        public static let separator = "---"
        public static let limit = 5

        public static func parse(_ text: String) -> (answer: String, versions: [String]) {
            parse(text, complete: true)
        }

        public static func parse(_ text: String, complete: Bool, limit: Int = limit) -> (answer: String, versions: [String]) {
            let lines = settled(Self.lines(text), complete: complete)
            return split(lines, scan(lines, limit: limit, complete: complete).blocks, unclosed: complete ? .shown : .hidden)
        }

        enum Unclosed { case shown, hidden, closed }

        static func split(_ lines: [String], _ blocks: [Block], unclosed: Unclosed) -> (answer: String, versions: [String]) {
            guard !blocks.isEmpty else { return (lines.joined(separator: "\n"), []) }
            var parts: [[String]] = [[]], next = 0
            for block in blocks {
                parts[parts.count - 1] += lines[next..<block.start]
                next = lines.count
                guard let end = block.end ?? (unclosed == .closed ? lines.count : nil) else {
                    if unclosed == .shown { parts[parts.count - 1] += lines[block.start...] }
                    break
                }
                if block.versions.isEmpty { parts[parts.count - 1] += lines[(block.start + 1)..<end] } else { parts.append([]) }
                next = end + 1
            }
            if next < lines.count { parts[parts.count - 1] += lines[next...] }
            let versions = blocks.last { ($0.end != nil || unclosed == .closed) && !$0.versions.isEmpty }?.versions ?? []
            let hidden = unclosed == .hidden && blocks.last?.end == nil
            guard parts.count > 1 || hidden else { return (parts[0].joined(separator: "\n"), []) }
            return (parts.map { trimmed($0[...]) }.filter { !$0.isEmpty }.joined(separator: "\n\n"), versions)
        }

        public static func writing(_ text: String, complete: Bool) -> String? {
            let all = Self.lines(text), lines = settled(all, complete: complete), (blocks, place) = scan(lines, complete: complete)
            let (answer, versions) = split(lines, blocks, unclosed: .closed)
            if let first = versions.first { return first }
            let mayOpen = lines.count < all.count && place == .answer
            return !complete && (blocks.last.map { $0.end == nil } == true || mayOpen) ? nil : answer
        }

        public static func text(_ answer: String, versions: [String]) -> String {
            guard !versions.isEmpty else { return answer }
            let block = "```\(tag)\n" + versions.map(written).joined(separator: "\n\(separator)\n") + "\n```"
            return answer.isEmpty ? block : answer + "\n\n" + block
        }

        static func lines(_ text: String) -> [String] {
            let lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
            return withFencesOnTheirOwnLines(lines.map(String.init))
        }

        static func trimmed(_ lines: ArraySlice<String>) -> String {
            lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
