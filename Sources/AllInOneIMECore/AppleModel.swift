import Foundation

public enum AppleModel {
    public static let modelName = "apple-on-device"
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!

    public static var system: any AppleModelBackend { Platform.current.onDeviceModel }

    static let answerRoom = 1000
    static let minimumAnswer = 256

    static func estimatedTokens(_ text: String) -> Int { text.utf8.count / 3 + 4 }

    public static func request(from body: ConverseRequest, maxTokens: Int, contextSize: Int) -> AppleModelRequest {
        let instructions = body.system.map(\.text).joined(separator: "\n\n")
        var examples: [AppleModelRequest.Turn] = []
        var pending: [String] = []
        for message in body.messages.dropLast() {
            let text = message.content.map(\.text).joined()
            if message.role == "assistant" {
                examples.append(.init(prompt: pending.joined(separator: "\n\n"), response: text))
                pending = []
            } else {
                pending.append(text)
            }
        }
        let prompt = (pending + body.messages.suffix(1).map { $0.content.map(\.text).joined() }).joined(separator: "\n\n")
        func size() -> Int {
            estimatedTokens(instructions) + estimatedTokens(prompt)
                + examples.reduce(0) { $0 + estimatedTokens($1.prompt) + estimatedTokens($1.response) }
        }
        let isRefine: (String) -> Bool = { $0.hasPrefix(refineTag) }
        let conversation = isRefine(prompt) ? examples.reversed().prefix { isRefine($0.prompt) }.count + 1 : 0
        let room = min(maxTokens, answerRoom, contextSize / 3)
        while examples.count > conversation, size() + room > contextSize { examples.removeFirst() }
        let answer = min(maxTokens, max(minimumAnswer, contextSize - size()))
        return AppleModelRequest(
            instructions: instructions, examples: examples, prompt: prompt,
            temperature: body.inferenceConfig.temperature, maximumResponseTokens: answer)
    }

    static func possiblyCut(_ text: String, limit: Int) -> Bool {
        Double(estimatedOutputTokens(text)) >= 0.9 * Double(limit)
    }

    static func estimatedOutputTokens(_ text: String) -> Int {
        let ascii = text.unicodeScalars.filter(\.isASCII).count
        return (ascii + 3) / 4 + text.unicodeScalars.count - ascii
    }

    static func mostlyLatin(_ text: String) -> Bool {
        var letters = 0, latin = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            switch scalar.value {
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF, 0x2C60...0x2C7F, 0xA720...0xA7FF,
                0xFF21...0xFF3A, 0xFF41...0xFF5A:
                latin += 1
            default: break
            }
        }
        return latin * 2 > letters
    }

    static let refineTag = Prompt.refineMessage("").replacingOccurrences(of: "</refine>", with: "")

    static func usersText(_ prompt: String) -> String {
        let text = wrappedText(prompt)
        return placeholder.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: "")
    }

    static let placeholder = try! NSRegularExpression(
        pattern: #"\[(?:"# + Redaction.Kind.allCases.map(\.rawValue).joined(separator: "|") + #")_\d{1,3}\]"#)

    private static func wrappedText(_ prompt: String) -> String {
        if let open = prompt.range(of: "<instruction>"), let start = prompt.range(of: "<text>", range: open.upperBound..<prompt.endIndex),
            let end = prompt.range(of: "</text>", options: .backwards), start.upperBound <= end.lowerBound
        {
            return String(prompt[start.upperBound..<end.lowerBound])
        }
        if prompt.hasPrefix(refineTag), prompt.hasSuffix("</refine>") {
            return String(prompt.dropFirst(refineTag.count).dropLast("</refine>".count))
        }
        return prompt.replacingOccurrences(of: "<selected_text>", with: "").replacingOccurrences(of: "</selected_text>", with: "")
    }

    static func unsupportedLanguage(of text: String, supported: Set<String>) -> String? {
        guard !supported.isEmpty, text.filter(\.isLetter).count >= 10, !mostlyLatin(text) else { return nil }
        guard let (language, confidence) = Platform.current.languages.dominantLanguage(of: text, among: []), confidence >= 0.8
        else { return nil }
        let code = String(language.prefix { $0 != "-" && $0 != "_" })
        return supported.contains(code) ? nil : code
    }

    public static func stream<C: Clock<Duration>>(
        _ body: ConverseRequest, backend: any AppleModelBackend, maxTokens: Int,
        timeout: TimeInterval, clock: C = ContinuousClock()
    )
        -> AsyncThrowingStream<BedrockStreamEvent, Error>
    {
        let availability = backend.availability
        guard availability == .available else {
            return AsyncThrowingStream { $0.finish(throwing: AppleModelError.unavailable(availability)) }
        }
        let request = request(from: body, maxTokens: maxTokens, contextSize: backend.contextSize)
        if unsupportedLanguage(of: usersText(request.prompt), supported: backend.supportedLanguages) != nil {
            return AsyncThrowingStream { $0.finish(throwing: AppleModelError.unsupportedLanguage) }
        }
        return AsyncThrowingStream { continuation in
            let lastActivity = Locked(initialState: C.Instant?.none)
            let task = Task {
                do {
                    var sent = String.UnicodeScalarView()
                    var text = ""
                    var outputTokens: Int?
                    lastActivity.withLock { $0 = clock.now }
                    for try await snapshot in backend.respond(to: request) {
                        lastActivity.withLock { $0 = clock.now }
                        text = snapshot.text
                        outputTokens = snapshot.outputTokens ?? outputTokens
                        let scalars = snapshot.text.unicodeScalars
                        if scalars.count >= sent.count, scalars.starts(with: sent) {
                            let delta = String.UnicodeScalarView(scalars.dropFirst(sent.count))
                            if !delta.isEmpty { continuation.yield(.textDelta(String(delta))) }
                        } else {
                            continuation.yield(.textReplaced(snapshot.text))
                        }
                        sent = scalars
                    }
                    let cut =
                        outputTokens.map { $0 >= request.maximumResponseTokens }
                        ?? possiblyCut(text, limit: request.maximumResponseTokens)
                    continuation.yield(.messageStop(reason: cut ? "max_tokens" : "end_turn"))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            let watchdog = Task {
                func deadline() -> C.Instant {
                    (lastActivity.withLock { $0 } ?? clock.now).advanced(by: .heldSeconds(timeout))
                }
                while !Task.isCancelled {
                    if clock.now >= deadline() {
                        await Task.yield()
                        guard clock.now >= deadline() else { continue }
                        task.cancel()
                        continuation.finish(throwing: AppleModelError.timedOut(timeout))
                        return
                    }
                    try? await clock.sleep(until: deadline(), tolerance: nil)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                watchdog.cancel()
            }
        }
    }
}

public enum AppleModelAvailability: String, Equatable, Sendable {
    case available
    case unsupportedSystem
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady

    public var isOffered: Bool { self != .unsupportedSystem }
}

public struct RecentAvailability: Sendable {
    public let lifetime: TimeInterval
    private var asked: (at: TimeInterval, availability: AppleModelAvailability)?

    public init(lifetime: TimeInterval = 10) { self.lifetime = lifetime }

    public mutating func availability(now: TimeInterval, ask: () -> AppleModelAvailability) -> AppleModelAvailability {
        if let asked, now >= asked.at, now - asked.at < lifetime { return asked.availability }
        let availability = ask()
        asked = (now, availability)
        return availability
    }
}

public struct AppleModelRequest: Equatable, Sendable {
    public struct Turn: Equatable, Sendable {
        public var prompt: String
        public var response: String

        public init(prompt: String, response: String) {
            self.prompt = prompt
            self.response = response
        }
    }

    public var instructions: String
    public var examples: [Turn]
    public var prompt: String
    public var temperature: Double?
    public var maximumResponseTokens: Int
}

public struct AppleModelSnapshot: Equatable, Sendable {
    public var text: String
    public var outputTokens: Int?

    public init(text: String, outputTokens: Int? = nil) {
        self.text = text
        self.outputTokens = outputTokens
    }
}

public protocol AppleModelBackend: Sendable {
    var availability: AppleModelAvailability { get }
    var contextSize: Int { get }
    var supportedLanguages: Set<String> { get }
    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error>
}

extension AppleModelBackend {
    public var presumedAvailability: AppleModelAvailability { self is any AppleGuidedBackend ? .available : availability }
}

public enum AppleModelError: Error, LocalizedError, Equatable {
    case unavailable(AppleModelAvailability)
    case contextExceeded
    case unsupportedLanguage
    case busy
    case timedOut(TimeInterval)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case let .unavailable(reason):
            switch reason {
            case .available: return nil
            case .unsupportedSystem: return "Apple Intelligence on this Mac needs macOS 26 or later"
            case .deviceNotEligible: return "This Mac can't run Apple Intelligence: choose another AI provider in the settings"
            case .appleIntelligenceNotEnabled:
                return "Apple Intelligence is off: turn it on in System Settings → Apple Intelligence & Siri"
            case .modelNotReady: return "Apple Intelligence isn't ready yet (the model may still be downloading): try again later"
            }
        case .contextExceeded:
            return "Too long for Apple Intelligence on this Mac (its context is small): shorten the text or use another provider"
        case .unsupportedLanguage:
            return "Apple Intelligence on this Mac doesn't support this language: use another provider for it"
        case .busy: return "Apple Intelligence is busy: try again in a moment"
        case let .timedOut(seconds):
            return "Apple Intelligence didn't answer within \(Int(clamping: seconds, rounding: .towardZero)) seconds"
        case let .failed(detail): return "Apple Intelligence: \(detail)"
        }
    }
}

struct UnsupportedBackend: AppleModelBackend {
    var availability: AppleModelAvailability { .unsupportedSystem }
    var contextSize: Int { 4096 }
    var supportedLanguages: Set<String> { [] }
    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        AsyncThrowingStream { $0.finish(throwing: AppleModelError.unavailable(.unsupportedSystem)) }
    }
}
