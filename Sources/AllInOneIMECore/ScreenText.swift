import Foundation

public struct ScreenText: Equatable, Sendable {
    public var transcript: ChatTranscript

    public init(transcript: ChatTranscript) {
        self.transcript = transcript
    }

    public init(lines: [RecognizedLine]) {
        transcript = ChatTranscript.make(lines: lines)
    }

    public var text: String { transcript.plainText }

    public var lineCount: Int { transcript.messages.count }

    public enum Problem: Error, Equatable, Sendable {
        case unsupported
        case noText
        case timedOut
    }

    public static let timeout: TimeInterval = 20

    static let minimumConfidence = 0.2

    public static func recognize(_ image: Data, with recognizer: any TextRecognizer, languages: [String],
                                 timeout: TimeInterval = ScreenText.timeout) async throws -> ScreenText {
        let lines = try await firstOf(seconds: timeout) { try await recognizer.recognize(image: image, languages: languages) }
        let kept = lines.filter { $0.confidence >= minimumConfidence && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !kept.isEmpty else { throw Problem.noText }
        let text = ScreenText(lines: kept)
        guard !text.transcript.messages.isEmpty else { throw Problem.noText }
        return text
    }

    static func firstOf<T: Sendable>(seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let resumed = Locked(initialState: false)
        let timer = Locked<Task<Void, Never>?>(initialState: nil)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            @Sendable func finish(_ result: Result<T, Error>) {
                guard resumed.withLock({ done in
                    if done { return false }
                    done = true
                    return true
                }) else { return }
                timer.withLock { $0?.cancel() }
                continuation.resume(with: result)
            }
            let task = Task {
                do { finish(.success(try await work())) } catch { finish(.failure(error)) }
            }
            let clock = Task {
                try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                task.cancel()
                finish(.failure(Problem.timedOut))
            }
            timer.withLock { $0 = clock }
            if resumed.withLock({ $0 }) { clock.cancel() }
        }
    }

    public static func languages(_ config: Config) -> [String] {
        let chinese = config.inputLanguages.contains(.chinese) || config.outputLanguages.contains { $0.code.hasPrefix("zh") }
        var codes: [String] = chinese ? (config.typedChinese.isTraditional ? ["zh-Hant", "zh-Hans"] : ["zh-Hans"]) : []
        codes += config.inputLanguages.map { recognizerCode(config.typedLanguage($0)) }
        codes += config.outputLanguages.map(recognizerCode)
        codes.append("en-US")
        var seen = Set<String>()
        return codes.filter { seen.insert($0).inserted }
    }

    static func recognizerCode(_ language: OutputLanguage) -> String {
        let table = ["en": "en-US", "zh": "zh-Hans", "zh-Hant": "zh-Hant", "zh-Hant-TW": "zh-Hant", "zh-Hant-HK": "zh-Hant",
                     "ja": "ja-JP", "ko": "ko-KR", "fr": "fr-FR", "de": "de-DE", "es": "es-ES", "pt": "pt-BR", "it": "it-IT", "ru": "ru-RU", "vi": "vi-VN", "th": "th-TH",
                     "id": "id-ID", "ar": "ar-SA", "hi": "hi-IN"]
        return table[language.code] ?? language.code
    }
}

public struct ChatTranscript: Equatable, Sendable {
    public enum Speaker: String, Equatable, Sendable {
        case them, me, unknown
    }

    public struct Message: Equatable, Sendable {
        public var speaker: Speaker
        public var text: String
        public var time: String?

        public init(speaker: Speaker, text: String, time: String? = nil) {
            self.speaker = speaker
            self.text = text
            self.time = time
        }

        var withTime: String { time.map { ChatTranscript.prefix($0) + text } ?? text }
    }

    public var messages: [Message]
    public var labelled: Bool

    public init(messages: [Message], labelled: Bool) {
        self.messages = messages
        self.labelled = labelled
    }

    public var text: String { render(messages) }

    public var plainText: String { messages.map(\.withTime).joined(separator: "\n") }

    public func last(_ count: Int, of speaker: Speaker = .them) -> [String] {
        Array(messages.filter { !labelled || $0.speaker == speaker }.suffix(count).map(\.text))
    }

    public func text(limit: Int) -> String {
        var kept: [Message] = []
        var total = 0
        for message in messages.reversed() {
            let line = render([message])
            let added = line.count + (kept.isEmpty ? 0 : 1)
            if total + added > limit {
                if kept.isEmpty { return String(line.suffix(limit)) }
                break
            }
            kept.insert(message, at: 0)
            total += added
        }
        return render(kept)
    }

    private func render(_ messages: [Message]) -> String {
        messages.map { message in
            labelled && message.speaker != .unknown ? message.speaker.rawValue + ": " + message.withTime : message.withTime
        }.joined(separator: "\n")
    }

    static func prefix(_ time: String) -> String { "[" + time + "] " }

    static func timeContent(_ prefix: NSRange) -> NSRange { NSRange(location: prefix.location + 1, length: prefix.length - 3) }

    private static let bracketedPrefix = try? NSRegularExpression(pattern: #"\[[^\[\]\r\n]+\] "#)

    static func times(in text: String) -> [NSRange] {
        guard text.utf8.contains(UInt8(ascii: "[")), let bracketedPrefix else { return [] }
        let ns = text as NSString
        return bracketedPrefix.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range).filter {
            let content = ns.substring(with: timeContent($0))
            return isTimeShaped(content) && MessageDates.hasOnlyDateNumbers(content)
        }
    }

    public static func make(lines: [RecognizedLine]) -> ChatTranscript {
        let sorted = lines.sorted { $0.box.minY != $1.box.minY ? $0.box.minY < $1.box.minY : $0.box.minX < $1.box.minX }
        var messages: [(message: Message, bottom: CGFloat, height: CGFloat)] = []
        var times: [String] = []
        for line in sorted {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let speaker = side(of: line.box)
            if speaker == .unknown, isTime(text), MessageDates.hasOnlyDateNumbers(text) {
                times.append(text)
                continue
            }
            if times.isEmpty, let last = messages.last, last.message.speaker == speaker, speaker != .unknown,
               line.box.minY - last.bottom < 1.2 * (last.height + line.box.height) / 2 {
                messages[messages.count - 1].message.text = join(last.message.text, text)
                messages[messages.count - 1].bottom = max(last.bottom, line.box.maxY)
                continue
            }
            let time = times.isEmpty ? nil : times.joined(separator: " ")
            messages.append((Message(speaker: speaker, text: text, time: time), line.box.maxY, line.box.height))
            times = []
        }
        if !times.isEmpty, !messages.isEmpty, messages[messages.count - 1].message.time == nil {
            messages[messages.count - 1].message.time = times.joined(separator: " ")
        }
        let them = messages.contains { $0.message.speaker == .them }, me = messages.contains { $0.message.speaker == .me }
        return ChatTranscript(messages: messages.map(\.message), labelled: them && me)
    }

    static func side(of box: CGRect) -> Speaker {
        if box.minX < 0.30, box.midX < 0.5 { return .them }
        if box.maxX > 0.70, box.midX > 0.5 { return .me }
        return .unknown
    }

    static func join(_ first: String, _ second: String) -> String {
        guard let last = first.last, let next = second.first else { return first + second }
        return Composer.joinsLines(last) && Composer.joinsLines(next) ? first + second : first + " " + second
    }

    static func isTime(_ text: String) -> Bool { text.count <= 24 && isTimeShaped(text) }

    private static func isTimeShaped(_ text: String) -> Bool {
        var rest = text.lowercased()
        let hasClock = rest.range(of: #"\d{1,2}[:：]\d{2}"#, options: .regularExpression) != nil
        let hasDate = rest.range(of: #"\d{1,4}[/.\-年月]\d{1,2}"#, options: .regularExpression) != nil
        for word in dayWords.sorted(by: { $0.count > $1.count }) { rest = rest.replacingOccurrences(of: word, with: " ") }
        let wordOnly = rest.trimmingCharacters(in: .whitespaces).isEmpty
        rest = rest.replacingOccurrences(of: #"[\d:：/.\-,年月日号\s]"#, with: "", options: .regularExpression)
        return rest.isEmpty && (hasClock || hasDate || wordOnly && text.count >= 2)
    }

    static let dayWords: [String] = [
        "今天", "昨天", "前天", "上午", "下午", "中午", "晚上", "凌晨", "早上", "傍晚", "星期一", "星期二", "星期三", "星期四",
        "星期五", "星期六", "星期日", "星期天", "周一", "周二", "周三", "周四", "周五", "周六", "周日", "周天",
        "today", "yesterday", "am", "pm", "a.m.", "p.m.", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
        "sunday", "mon", "tue", "wed", "thu", "fri", "sat", "sun", "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug",
        "sep", "oct", "nov", "dec",
    ]
}
