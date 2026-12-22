import Foundation
import Testing
@testable import AllInOneIMECore

struct RandomReplyAnswer {
    var text = ""
    var rows: [String] = []
    var closedAt: [Int] = []
    var isWellFormed = false
    var request: [String] = []
    var rowsWhileItArrives: Int?

    private var random: DraftsParserPropertyTests.Seeded
    private var newline = "\n"
    private var open = false
    private var isSwallowed = false
    private var written = 0
    private var empty = 0
    private var named: String?
    private var strays = true
    private var openToTheEnd: Set<String> = []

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
    private static let balanced = ["hm", "<reply>Draft one</reply>", "<Reply>Draft two</Reply>", "<reply></reply>", "<rep", "```", "2 < 3", ""]
    private static let overlapping = [
        "think": ["thinking", "thinking_budget"], "thinking": ["think", "thinking_budget"], "thinking_budget": ["think", "thinking"],
        "thought": ["thoughts"], "thoughts": ["thought"], "reasoning": ["reasoning_effort"], "reasoning_effort": ["reasoning"],
    ]
    private static let neverClosed = ["inner_monologue", "max_thinking_length", "thinking_budget", "thought", "thoughts"]
    private static let afterNeverClosed = ["", " is a tag", "hm", "Let me see.\n2 < 3", "<reply>Draft half", "\n<Reply >Draft half", "<rep", "```"]
    private static let prefixes = ["", "ai:", "x:ai:"]
    private static let names = overlapping.keys.sorted() + ["reflection"]
    private static let prefixed = prefixes.flatMap { prefix in names.map { prefix + $0 } }
    private static let namings = ["wrap it in <%@>", "wrap it in <%@ > please", "start with <%@/>, then yes", "say what <%@", "SEND <%@>why</%@>"]

    init(seed: UInt64) {
        random = .init(state: seed)
        if chance(4) { newline = "\r\n" }
        if chance(3) {
            let tag = pick(Self.prefixes) + pick(Self.overlapping.keys.sorted())
            named = tag
            request = [pick(Self.namings).replacingOccurrences(of: "%@", with: chance(4) ? tag.uppercased() : tag)]
        }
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
    private var closesHere: Int { rowsWhileItArrives == nil ? length : .max }

    private mutating func writeOutside() {
        for _ in 0..<Int.random(in: 0...2, using: &random) {
            if chance(3) { line(block()) } else { line(pick(withoutStrays(Self.outside))) }
        }
        guard chance(20) else { return }
        line(pick(["<scratchpad>", "<SCRATCHPAD>", "< Scratchpad >", "<ai:scratchpad>"]))
        isSwallowed = true
    }

    private func withoutStrays(_ pieces: [String]) -> [String] { strays ? pieces : pieces.filter { $0 != "</reply>" } }

    private mutating func blockName(in outer: String?, except taken: Set<String> = []) -> String {
        func bare(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
        let base = (outer ?? named).map(bare), near = base.map { [$0] + (Self.overlapping[$0] ?? []) } ?? []
        let from = base != nil && chance(2) ? Self.prefixed.filter { near.contains(bare($0)) } : pick([Self.names, Self.prefixed])
        return pick((from + Self.prefixes.map { $0 + "reflection" }).filter { $0 != named && $0 != outer && !taken.contains($0) })
    }

    private static let openings = ["<%@>", "<%@>", "<%@ >", "< %@ >", "<%@ type=\"long\">"]

    private mutating func neverClosedTag() -> String {
        let prefix = pick(Self.prefixes), name = pick(Self.neverClosed.map { prefix + $0 }.filter { $0 != named }), before = chance(3) ? block() + newline : ""
        let after = pick(Self.afterNeverClosed)
        rowsWhileItArrives = rowsWhileItArrives ?? rows.count
        if after.lowercased().contains("<reply") {
            strays = false
            openToTheEnd.insert(name)
        }
        return selfClosingTags() + before + pick(Self.openings).replacingOccurrences(of: "%@", with: chance(3) ? name.uppercased() : name) + after
            + (chance(4) ? " </\(name) here" : "")
    }

    private mutating func block(in outer: String? = nil) -> String {
        let name = blockName(in: outer, except: openToTheEnd)
        let open = pick(Self.openings), close = pick(["</%@>", "</%@>", "</%@ >", "< / %@ >"])
        func tag(_ form: String, _ name: String) -> String { form.replacingOccurrences(of: "%@", with: name) }
        var inside = ""
        let mentionsItself = outer == nil && name != "think" && chance(6)
        if mentionsItself {
            rowsWhileItArrives = rowsWhileItArrives ?? rows.count
            inside = "I use \(tag(open, name)) here." + newline
        }
        for _ in 0..<Int.random(in: 0...4, using: &random) {
            inside += mentionsItself ? pick(Self.balanced) + newline : (outer == nil && chance(4) ? block(in: name) : pick(withoutStrays(Self.inBlock) + ["Use </\(name) here", "< / \(name.uppercased())"])) + newline
        }
        return tag(open, chance(4) ? name.capitalized : name) + inside + tag(close, chance(4) ? name.uppercased() : name)
    }

    private mutating func selfClosingTags() -> String {
        guard chance(3) else { return "" }
        return (0..<Int.random(in: 1...3, using: &random)).map { _ in
            pick(["<%@/>", "<%@ />", "< %@/>"]).replacingOccurrences(of: "%@", with: blockName(in: nil)) + pick(["", " ", newline])
        }.joined()
    }

    private mutating func void() -> String {
        if !isSwallowed, chance(3) { return neverClosedTag() }
        guard chance(2) else { return pick(Self.voids.filter { void in named.map { !void.contains("<\($0)>") } ?? true }) }
        return selfClosingTags() + openingBlocks()
    }

    private mutating func openingBlocks() -> String {
        (0..<Int.random(in: 1...2, using: &random)).map { _ in block() }.joined(separator: pick(["", " ", newline]))
    }

    private func withoutOpeningBlock(_ reply: String) -> String {
        let block = "<thinking>hm</thinking> "
        return named != "thinking" && reply.hasPrefix(block) ? String(reply.dropFirst(block.count)) : reply
    }

    private mutating func writeReply() {
        text += pick(["<reply>", "<reply>", "<Reply>", "< reply >", "<REPLY >"])
        if open { closedAt[closedAt.count - 1] = closesHere }
        open = false
        let isEmpty = chance(8)
        var lines = [pick(Self.ends)]
        while chance(2) { lines.append(pick(Self.middles)) }
        if lines.count > 1 { lines.append(pick(Self.ends)) }
        if let named, chance(4) { lines = ["<\(named)>\(pick(["hm", "10", "Let me look."]))</\(named)>"] }
        let edge = pick(["", "", " ", newline])
        let opening = !isEmpty && chance(6) ? (chance(3) ? "" : openingBlocks()) + selfClosingTags() + pick(["", " ", newline]) : ""
        text += edge + (isEmpty ? void() : opening + lines.joined(separator: newline)) + edge
        if !isSwallowed {
            written += 1
            if isEmpty { empty += 1 } else { rows.append(withoutOpeningBlock(lines.joined(separator: "\n"))) }
        }
        if !isEmpty, !isSwallowed, chance(8) {
            closedAt.append(.max)
            open = true
        } else {
            text += pick(["</reply>", "</reply>", "</Reply>", "< /reply >", "</ REPLY>"])
            if !isEmpty, !isSwallowed { closedAt.append(closesHere) }
        }
        text += pick([newline, newline, "", newline + newline])
    }
}

struct ReplyMarksPropertyTests {
    static func problem(_ answer: RandomReplyAnswer, upTo length: Int) -> String? {
        let prefix = String(String.UnicodeScalarView(answer.text.unicodeScalars.prefix(length)))
        let shown = ReplyParser.parse(prefix, isFinal: false, request: answer.request)
        let closed = answer.closedAt.prefix(3).filter { $0 <= length }.count
        guard shown.count <= 3, shown.filter(\.isComplete).count == closed, shown.prefix(closed).allSatisfy(\.isComplete),
              shown.count <= min(closed + 1, answer.rowsWhileItArrives ?? answer.rows.count) else {
            return "\(closed) replies are closed, shown \(shown) for \(prefix.debugDescription), asked \(answer.request)"
        }
        for (row, reply) in zip(shown, answer.rows) {
            let fits = row.isComplete ? row.text == reply : reply.unicodeScalars.starts(with: row.text.unicodeScalars)
            guard fits else { return "\(row.text.debugDescription) is not in \(reply.debugDescription) for \(prefix.debugDescription), asked \(answer.request)" }
        }
        return nil
    }

    static func problem(_ answer: RandomReplyAnswer) -> String? {
        let final = ReplyParser.parse(answer.text, isFinal: true, request: answer.request), expected = answer.rows.prefix(3).map { CandidateLine($0) }
        guard final != expected else { return nil }
        return "read as \(final.map(\.text)), not \(expected.map(\.text)), for \(answer.text.debugDescription), asked \(answer.request)"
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

    static let pieces = [
        "<reply>", "<reply>", "<Reply >", "</reply>", "</reply>", "< / REPLY >", "<think>", "<think>", "</think>", "</think>", "<ai:Think >", "</ai:think>",
        "<reasoning>", "</reasoning>", "<thinking/>", "</think ", "Hi", "I use <think> here.", "\n", "```\n", "<rep", "2 < 3",
    ]

    static func rowWithATag(_ text: String, isFinal: Bool, request: [String]) -> String? {
        ReplyParser.parse(text, isFinal: isFinal, request: request).map(\.text).first {
            $0.range(of: #"<\s*/?\s*reply\s*>"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    @Test func whateverAnAnswerHoldsNoRowHasAReplyTag() {
        var random = DraftsParserPropertyTests.Seeded(state: 20_261_223), problems: [String] = []
        for index in 0..<2000 {
            let text = (0..<Int.random(in: 1...(index < 150 ? 8 : 14), using: &random)).map { _ in Self.pieces.randomElement(using: &random) ?? "" }.joined()
            let request = index % 4 == 3 ? ["wrap it in <think>"] : []
            if let row = Self.rowWithATag(text, isFinal: true, request: request) {
                problems.append("finished: \(row.debugDescription) for \(text.debugDescription), asked \(request)")
            }
            guard index < 150 else { continue }
            let row = (0...text.count).lazy.compactMap { Self.rowWithATag(String(text.prefix($0)), isFinal: false, request: request) }.first
            if let row { problems.append("arriving: \(row.debugDescription) for \(text.debugDescription), asked \(request)") }
        }
        Self.expectNone(problems, of: 2000)
    }

    @Test func onlyAnAnswerThatIsNotWellFormedIsAskedForAgain() async {
        var problems: [String] = []
        for seed: UInt64 in 5000..<5060 {
            let answer = RandomReplyAnswer(seed: seed)
            let model = ReplyMarksModel([.answer(answer.text), .answer(answer.text)])
            let input = answer.request.first.map { Prompt.replyMessage(ReplyContext(intent: $0, message: "Lunch?")) } ?? ReplyMarksAcceptanceTests.input
            let outcome = await ReplyMarksAcceptanceTests.ask(ReplyMarksAcceptanceTests.converter(model), input)
            let rows = ReplyMarksAcceptanceTests.rows(outcome) ?? [], requests = model.requests.count
            if rows != Array(answer.rows.prefix(3)) || requests != (answer.isWellFormed ? 1 : 2) {
                problems.append("seed \(seed): \(requests) requests, rows \(rows) for \(answer.text.debugDescription), asked \(answer.request)")
            }
        }
        Self.expectNone(problems, of: 60)
    }
}
