import Foundation

extension Converter {
    typealias StreamedAnswer = (text: String, firstToken: TimeInterval?, stopReason: String?)

    func readVersions(_ asked: Int?, _ stream: () -> AsyncThrowingStream<BedrockStreamEvent, Error>, since started: ContinuousClock.Instant,
                      _ progress: (_ text: String, _ firstToken: TimeInterval?) -> Void) async throws -> StreamedAnswer {
        let first = try await Self.readStream(stream(), since: started, progress)
        let given = AICommand.versionsGiven(in: first.text)
        guard given > 0, first.stopReason != "max_tokens", AICommand.fallsShort(of: asked, in: first.text),
              !AnswerTags.isTagsOnly(first.text, request: []) else { return first }
        try Task.checkCancellation()
        Self.versionsLog.notice("AI answer: \(given) of \(asked ?? 0) versions; asked again once")
        do {
            let second = try await Self.readStream(stream(), since: started) { text, _ in
                guard AICommand.round(question: "", written: text, complete: false).versions.count > given else { return }
                progress(text, first.firstToken)
            }
            guard AICommand.versionsGiven(in: second.text) > given else { return first }
            return (second.text, first.firstToken, second.stopReason)
        } catch where !Task.isCancelled {
            Self.versionsLog.notice("AI answer: the second request failed; the first answer stays")
            return first
        }
    }

    private static let versionsLog = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")
}
