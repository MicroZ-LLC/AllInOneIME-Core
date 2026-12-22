import Foundation
import Testing
@testable import AllInOneIMECore

struct RandomReplyAnswer {
    var text = ""
    var rows: [String] = []
    var closedAt: [Int] = []
    var isWellFormed = false

    private var random: DraftsParserPropertyTests.Seeded
    private var newline = "\n"
    private var open = false
    private var isSwallowed = false
    private var written = 0
    private var empty = 0

    private static let ends = [
        "See you at noon.", "I <3 you", "2 < 3, so yes", "Use <think> here", "<b>Yes</b> please", "a <rep b", "好的，明天见", "👍",
        "1. Sure", "Option 2: fine", "Set <reasoning_effort>10</reasoning_effort> now", "<thinking>hm</thinking> Sure.", "Two things:",
    ]
    private static let middles = ends + ["", "", "---", "***", "```", "</b>", "- item", "  indented"]
    private static let voids = ["", " ", "\n\n", "<reasoning_effort>10</reasoning_effort>", "<thinking>Let me look.</thinking>", "<think>\nhm\n</think>"]
    private static let outside = [
        "Here are three replies:", "---", "Option 2:", "3.", "```", "<b>bold</b>", "</reply>", "2 < 3", "<rep", "< /re", "<thinking/>",
        "</think>", "<br>", "", "a > b", "回复：",
    ]
    private static let inBlock = [
        "hm", "<reply>Draft one</reply>", "<Reply>Draft two</Reply>", "<reply>Draft half", "</reply>", "<rep", "```", "---",
        "<inner_monologue>so", "<reply></reply>", "2 < 3", "",
    ]
    private static let names = [("thinking", "thinking"), ("think", "think"), ("reasoning", "reasoning"), ("Think", "THINK"), ("reflection", "reflection")]

    init(seed: UInt64) {
        random = .init(state: seed)
        if chance(4) { newline = "\r\n" }
        let isFenced = chance(5)
        if isFenced { line("```") }
        let count = pick([3, 3, 3, 3, 3, 0, 1, 2, 4, 6])
        for _ in 0..<count {
            if !open { writeOutside() }
            writeReply()
        }
        if !open { writeOutside() }
        if isFenced { line((text.hasSuffix(newline) ? "" : newline) + "```") }
        isWellFormed = written == 3 && empty == 0
        if open { closedAt[closedAt.count - 1] = .max }
    }

    private mutating func chance(_ of: Int) -> Bool { Int.random(in: 0..<of, using: &random) == 0 }
    private mutating func pick<T>(_ from: [T]) -> T { from[Int.random(in: 0..<from.count, using: &random)] }
    private mutating func line(_ added: String) { text += added + newline }
    private var length: Int { text.unicodeScalars.count }

    private mutating func writeOutside() {
        for _ in 0..<Int.random(in: 0...2, using: &random) {
            if chance(3) { writeBlock() } else { line(pick(Self.outside)) }
        }
        guard chance(20) else { return }
        line("<scratchpad>")
        isSwallowed = true
    }

    private mutating func writeBlock() {
        let name = pick(Self.names)
        text += "<\(name.0)>"
        for _ in 0..<Int.random(in: 0...4, using: &random) { line(pick(Self.inBlock)) }
        line("</\(name.1)>")
    }

    private mutating func writeReply() {
        text += pick(["<reply>", "<reply>", "<Reply>", "< reply >", "<REPLY >"])
        if open { closedAt[closedAt.count - 1] = length }
        open = false
        let isEmpty = chance(12)
        var lines = [pick(Self.ends)]
        while chance(2) { lines.append(pick(Self.middles)) }
        if lines.count > 1 { lines.append(pick(Self.ends)) }
        let edge = pick(["", "", " ", newline])
        text += edge + (isEmpty ? pick(Self.voids) : lines.joined(separator: newline)) + edge
        if !isSwallowed {
            written += 1
            if isEmpty { empty += 1 } else { rows.append(lines.joined(separator: "\n")) }
        }
        if !isEmpty, !isSwallowed, chance(8) {
            closedAt.append(.max)
            open = true
        } else {
            text += pick(["</reply>", "</reply>", "</Reply>", "< /reply >", "</ REPLY>"])
            if !isEmpty, !isSwallowed { closedAt.append(length) }
        }
        text += pick([newline, newline, "", newline + newline])
    }
}

struct ReplyMarksPropertyTests {
    static func problem(_ answer: RandomReplyAnswer, upTo length: Int) -> String? {
        let prefix = String(String.UnicodeScalarView(answer.text.unicodeScalars.prefix(length)))
        let shown = ReplyParser.parse(prefix, isFinal: false)
        let closed = answer.closedAt.prefix(3).filter { $0 <= length }.count
        guard shown.count <= 3, shown.filter(\.isComplete).count == closed, shown.prefix(closed).allSatisfy(\.isComplete),
              shown.count <= min(closed + 1, answer.rows.count) else {
            return "\(closed) replies are closed, shown \(shown) for \(prefix.debugDescription)"
        }
        for (row, reply) in zip(shown, answer.rows) {
            let fits = row.isComplete ? row.text == reply : reply.unicodeScalars.starts(with: row.text.unicodeScalars)
            guard fits else { return "\(row.text.debugDescription) is not in \(reply.debugDescription) for \(prefix.debugDescription)" }
        }
        return nil
    }

    static func problem(_ answer: RandomReplyAnswer) -> String? {
        let final = ReplyParser.parse(answer.text, isFinal: true), expected = answer.rows.prefix(3).map { CandidateLine($0) }
        return final == expected ? nil : "read as \(final.map(\.text)), not \(expected.map(\.text)), for \(answer.text.debugDescription)"
    }

    static func expectNone(_ problems: [String], of count: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(problems.isEmpty, "\(problems.count) of \(count):\n\(problems.prefix(6).joined(separator: "\n"))", sourceLocation: sourceLocation)
    }

    @Test func aFinishedAnswerGivesExactlyItsReplies() {
        let seeds: Range<UInt64> = 0..<4000
        Self.expectNone(seeds.compactMap { seed in Self.problem(RandomReplyAnswer(seed: seed)).map { "seed \(seed): \($0)" } }, of: seeds.count)
    }

    @Test func rowsOfAStreamedAnswerOnlyGrowIntoItsReplies() {
        let seeds: Range<UInt64> = 0..<2000
        var random = DraftsParserPropertyTests.Seeded(state: 20_261_222), problems: [String] = []
        for seed in seeds {
            let answer = RandomReplyAnswer(seed: seed), length = answer.text.unicodeScalars.count
            let cuts = seed < 40 ? Array(0...length) : (0..<4).map { _ in Int.random(in: 0...length, using: &random) }
            if let problem = cuts.lazy.compactMap({ Self.problem(answer, upTo: $0) }).first { problems.append("seed \(seed): \(problem)") }
        }
        Self.expectNone(problems, of: seeds.count)
    }

    @Test func onlyAnAnswerThatIsNotWellFormedIsAskedForAgain() async {
        var problems: [String] = []
        for seed: UInt64 in 5000..<5060 {
            let answer = RandomReplyAnswer(seed: seed)
            let model = ReplyMarksModel([.answer(answer.text), .answer(answer.text)])
            let outcome = await ReplyMarksAcceptanceTests.ask(ReplyMarksAcceptanceTests.converter(model))
            let rows = ReplyMarksAcceptanceTests.rows(outcome) ?? [], requests = model.requests.count
            if rows != Array(answer.rows.prefix(3)) || requests != (answer.isWellFormed ? 1 : 2) {
                problems.append("seed \(seed): \(requests) requests, rows \(rows) for \(answer.text.debugDescription)")
            }
        }
        Self.expectNone(problems, of: 60)
    }
}
