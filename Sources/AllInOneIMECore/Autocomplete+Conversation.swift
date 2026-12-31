import Foundation

extension Autocomplete {
    public typealias MessagesReader = @Sendable (_ stopped: @escaping @Sendable () -> Bool) -> [ChatTranscript.Message]

    public static let messagesRead = 700
    public static let messagesSent = 600
    public static let messagesBudget: TimeInterval = 0.2
    public static let messagesWait: TimeInterval = 0.3

    static let conversationTags = ["<conversation>", "</conversation>", "<me>", "</me>", "<them>", "</them>"]

    public static func sendsMessages(_ config: Config) -> Bool {
        config.agentPageContext && Features.frontContext
    }
}

extension Autocomplete {
    static func checkStillOn(in app: String?, _ asked: Config, now: Config) throws {
        if isOn(in: app, config: asked, stopped: false), !isOn(in: app, config: now, stopped: false) { throw CancellationError() }
    }

    static func outgoing(_ context: Context, config: Config) -> (context: Context, redaction: Redaction?) {
        let messages =
            config.autocomplete && sendsMessages(config)
            ? told(context.messages, names: Prompt.names(config.yourName)) : []
        let texts = messages.map { $0.text + "\n" } + [context.before, context.after]
        let verdict = Egress.check(texts, to: .provider, settings: config.redaction)
        let hidden = verdict.sent(texts) ?? []
        guard hidden.count == texts.count else { return (Context(before: ""), verdict.restore) }
        let going = latest(zip(messages, hidden).map { $0.sent($1) })
        guard messages.isEmpty || !going.isEmpty else {
            return outgoing(Context(before: context.before, after: context.after), config: config)
        }
        return (Context(before: hidden[messages.count], after: hidden[messages.count + 1], messages: going), verdict.restore)
    }

    private static func told(_ messages: [ChatTranscript.Message], names: [String]) -> [Told] {
        messages.compactMap { message in
            let text = String(message.text.map { $0.isNewline ? " " : $0 }).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            let isUsers = message.speaker == .unknown && opens(text, withOneOf: names)
            return Told(speaker: isUsers ? .me : message.speaker, text: text, mayStartInsideAWord: message.text.count >= messagesRead)
        }
    }

    private static func opens(_ text: String, withOneOf names: [String]) -> Bool {
        names.contains { name in
            guard let found = text.range(of: name, options: [.anchored, .caseInsensitive]) else { return false }
            let rest = text[found.upperBound...]
            if let next = rest.first, next == ":" || next == "：" { return true }
            let words = rest.drop { $0.isWhitespace || $0.isPunctuation }.split(whereSeparator: \.isWhitespace)
                .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            return words.isEmpty || MessageDates.openingClockTime(behindDay(words).prefix(MessageDates.longestTime)) != nil
        }
    }

    private static let days: [(words: Set<String>, then: [[String]])] = [
        (["오늘", "어제", "그저께"], [["오전"], ["오후"]]), (["heute", "gestern"], [["um"]]), (["aujourd'hui", "hier"], [["à"]]),
        (["hoy", "ayer"], [["a", "las"], ["a", "la"]]), (["hoje", "ontem"], [["às"]]), (["오전", "오후"], []),
    ]

    private static func behindDay(_ words: [String]) -> [String] {
        let small = words.prefix(3).map { $0.lowercased().replacingOccurrences(of: "’", with: "'") }
        guard let first = small.first, let day = days.first(where: { $0.words.contains(first) }) else { return words }
        let then = day.then.first { small.dropFirst().starts(with: $0) } ?? []
        return Array(words.dropFirst(1 + then.count))
    }

    private struct Told {
        var speaker: ChatTranscript.Speaker
        var text: String
        var mayStartInsideAWord: Bool

        func sent(_ hidden: String) -> Told {
            Told(
                speaker: speaker, text: hidden.hasSuffix("\n") ? String(hidden.dropLast()) : hidden,
                mayStartInsideAWord: mayStartInsideAWord)
        }
    }

    private static func latest(_ messages: [Told]) -> [ChatTranscript.Message] {
        var kept: [ChatTranscript.Message] = []
        var room = messagesSent
        for message in messages.reversed() where !message.text.isEmpty {
            let isNewest = kept.isEmpty
            let text = isNewest ? end(of: message) : message.text
            let needed = text.count + (isNewest ? 0 : 1)
            guard !text.isEmpty, needed <= room else { break }
            room -= needed
            kept.append(ChatTranscript.Message(speaker: message.speaker, text: text))
        }
        return kept.reversed()
    }

    private static func end(of message: Told) -> String {
        let text = message.text
        let certain = message.mayStartInsideAWord ? text.count - (messagesRead - messagesSent) : text.count
        guard min(certain, messagesSent) < text.count else { return text }
        let start = text.index(text.endIndex, offsetBy: -max(min(certain, messagesSent), 0))
        let placeholders = AppleModel.placeholder.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
        let cutThrough = placeholders.first { $0.lowerBound < start && start < $0.upperBound }
        return String(text[(cutThrough?.upperBound ?? start)...])
    }
}

extension Autocomplete {
    static func suggestion(_ raw: String, for sent: Context, typed: String, onDevice: Bool = false, restore: (String) -> String) -> String?
    {
        func restored(_ line: String) -> String { String(restore(line).map { $0.isNewline ? " " : $0 }) }
        guard !sent.messages.isEmpty else { return trimmed(raw, before: sent.before, after: sent.after, onDevice: onDevice).map(restored) }
        let said = conversationTags.reduce(Redaction.xmlUnescaped(raw)) { $0.replacingOccurrences(of: $1, with: "") }
        guard let line = trimmed(said, before: sent.before, after: sent.after, onDevice: onDevice),
            !repeatsAMessage(line, in: sent), !bringsALink(line, before: sent.before)
        else { return nil }
        let shown = restored(line)
        return bringsALink(shown, before: typed) ? nil : shown
    }

    static func caretSentence(_ before: String) -> String {
        var rest = caretLine(before)
        while let end = sentenceEnd(in: rest) { rest = String(rest[end...]) }
        return rest
    }

    private static func repeatsAMessage(_ line: String, in sent: Context) -> Bool {
        let messages = sent.messages.map { tokens($0.text) }
        let asks = line.hasSuffix("?") || line.hasSuffix("？")
        return stands(tokens(caretSentence(sent.before) + line), inOneOf: messages) || asks && stands(tokens(line), inOneOf: messages)
    }

    private static func stands(_ said: [String], inOneOf messages: [[String]]) -> Bool {
        guard weight(said) >= copiedRun else { return false }
        return messages.contains { there in
            there.count >= said.count
                && (0...(there.count - said.count)).contains { there[$0..<($0 + said.count)].elementsEqual(said) }
        }
    }

    private static func bringsALink(_ line: String, before: String) -> Bool { holdsALink(line) && !holdsALink(before) }

    private static func holdsALink(_ text: String) -> Bool {
        let text = text.lowercased()
        return text.contains("://") || text.contains("www.")
    }
}

extension Converter {
    func autocompleteReady(app: String?, asked first: Config?) async throws
        -> (fast: FastRoute, credentials: CredentialLoader, key: ChatClient.KeyLoader)
    {
        let asked = try autocompleteSettings(app: app)
        try Autocomplete.checkStillOn(in: app, first ?? asked.config, now: asked.config)
        let credentials = try await credentialsReady(for: asked)
        let (load, hosted) = (loadKey, asked.config.provider == .hosted ? try hostedKey(asked.config) : nil)
        let fast = try autocompleteSettings(app: app)
        try Autocomplete.checkStillOn(in: app, asked.config, now: fast.config)
        return (fast, credentials, { provider, host in try hosted.flatMap { provider == .hosted ? $0 : nil } ?? load(provider, host) })
    }

    private func hostedKey(_ config: Config) throws -> String {
        guard let host = HTTPProviders.host(of: config.settings(for: .hosted)), let key = try loadKey(.hosted, host),
            !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw ProviderError.signedOut }
        return key
    }
}
