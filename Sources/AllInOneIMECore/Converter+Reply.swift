import Foundation

extension Converter {
    func runReply(
        input: String, escapedLayers: [NSRange] = [], app: String?, fresh: Bool, turns: [Refinement.Turn],
        continuation: AsyncThrowingStream<ConversionUpdate, Error>.Continuation
    ) async throws {
        let started = ContinuousClock.now
        func elapsed() -> TimeInterval { Self.seconds(since: started) }
        let route = try fastSettings(app: app)
        let config = route.config
        let tone = TranslateMode.tone(app: app, config: config)
        let appClass = AppClass(app: app)
        let (redaction, (_, lastMessage)) = redacting(route) { redaction -> (String, String) in
            let sent = redaction?.hide(input, escapedLayers: escapedLayers) ?? input
            return (sent, Self.hideTurns(turns, with: &redaction) ?? sent)
        }
        let hidden = redaction?.count ?? 0
        let key =
            "@reply|\(route.model)|\(Prompt.replyVersion)|\(tone.rawValue)|\(appClass)|\(input)"
            + (turns.isEmpty ? "" : "|" + Prompt.turnsKey(turns)) + Self.layersKey([escapedLayers])
        if !fresh, let hit = cache.withLock({ $0.get(key) }) {
            continuation.yield(
                ConversionUpdate(
                    result: hit, rawText: "", isFinal: true, elapsed: elapsed(),
                    firstTokenLatency: nil, fromCache: true, hidden: hidden))
            return
        }
        let request = Prompt.replyRequest(input: input, tone: tone, appClass: appClass, config: config, turns: turns)
        let asked = [Self.intent(in: input)] + turns.map(\.instruction)
        let hasContext = Prompt.holdsReplyContext(input)
        let sent = redaction?.protect(request, sent: lastMessage) ?? request
        func update(_ result: ConversionResult, _ answer: ReplyAnswer, isFinal: Bool) -> ConversionUpdate {
            ConversionUpdate(
                result: result, rawText: result.isEmpty ? "" : answer.text, isFinal: isFinal, elapsed: elapsed(),
                firstTokenLatency: answer.firstToken, fromCache: false, hidden: hidden)
        }
        var last = ConversionResult.empty, shown: ReplyAnswer?
        func read(over kept: Int) async throws -> ReplyAnswer {
            let (text, firstToken, stopReason) = try await Self.readStream(stream(sent, route), since: started) { text, firstToken in
                let result = Self.replies(text, isFinal: false, asked, hasContext: hasContext, redaction)
                guard result != last, kept == 0 || result.versions.filter(\.isComplete).count > kept else { return }
                let answer = ReplyAnswer(text: text, asked: asked, hasContext: hasContext, firstToken: firstToken, isCut: true)
                (last, shown) = (result, answer)
                continuation.yield(update(result, answer, isFinal: false))
            }
            return ReplyAnswer(text: text, asked: asked, hasContext: hasContext, firstToken: firstToken, isCut: stopReason == "max_tokens")
        }
        var answer = try await read(over: 0)
        try Task.checkCancellation()
        shown = nil
        if !answer.isCut, !answer.isWellFormed {
            Self.replyLog.notice("AI answer: \(answer.rows.count) marked replies; asked again once")
            do {
                let second = try await read(over: answer.rows.count)
                try Task.checkCancellation()
                if second.isWellFormed || second.rows.count > answer.rows.count { answer = second }
            } catch  where !answer.rows.isEmpty && !Task.isCancelled {
                Self.replyLog.notice("AI answer: the second request failed; the replies shown so far stay")
                if let shown { answer = shown }
            }
        }
        var final = Self.replies(answer.text, isFinal: !answer.isCut, asked, hasContext: hasContext, redaction)
        final.versions = final.versions.filter(\.isComplete)
        let kept = final
        if answer.isWellFormed { cache.withLock { $0.set(key, kept) } }
        continuation.yield(update(final, answer, isFinal: true))
    }

    private static let replyLog = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    private static func intent(in input: String) -> String {
        guard let open = input.range(of: "<intent>"), let close = input.range(of: "</intent>", range: open.upperBound..<input.endIndex)
        else {
            return ""
        }
        return Redaction.xmlUnescaped(String(input[open.upperBound..<close.lowerBound]))
    }

    private static func replies(
        _ text: String, isFinal: Bool, _ asked: [String], hasContext: Bool,
        _ redaction: Redaction?
    ) -> ConversionResult {
        ConversionResult(
            versions: ReplyParser.parse(text, isFinal: isFinal, request: asked, hasContext: hasContext).map { line in
                CandidateLine(redaction?.restore(line.text, complete: line.isComplete) ?? line.text, isComplete: line.isComplete)
            })
    }
}

private struct ReplyAnswer {
    var text: String
    var asked: [String]
    var hasContext: Bool
    var firstToken: TimeInterval?
    var isCut = false

    var rows: [CandidateLine] { ReplyParser.parse(text, isFinal: !isCut, request: asked, hasContext: hasContext).filter(\.isComplete) }
    var isWellFormed: Bool { !isCut && ReplyParser.isWellFormed(text, request: asked, hasContext: hasContext) }
}
