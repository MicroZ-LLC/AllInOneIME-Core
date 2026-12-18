import Foundation

/// The models that refuse a temperature: reasoning models, and ones that won't take it along with top_p ("temperature
/// and top_p cannot both be specified"). A request whose temperature such a model refuses before any answer goes again
/// once without it (`adapting`), and the model is remembered by provider and model: for the process, and in
/// `unsupported-temperature.json` among the caches (`CorePaths.cacheDir`), never in config.json. Its requests then go
/// without a temperature from the start; every other model still gets the one the user set (on Bedrock, the request's own
/// where it has one: the Assistant's and Check for problems' 0; the Claude API and OpenAI-compatible services send the
/// provider's settings' one, `HTTPProviders.makeRequest`). Only the providers' and models' names are kept: no request,
/// answer or key. Bedrock, the Claude API and OpenAI-compatible services use it; Gemini and AllInOneIME Cloud send theirs
/// as before. Privacy → Learned… lists them and forgets them (`LearnedStore`: `models`, `forget`).
public final class TemperatureSupport: Sendable {
    /// The app's own (`BedrockClient()`'s): in the caches.
    public static let shared = TemperatureSupport(file: CorePaths.cacheDir.appendingPathComponent("unsupported-temperature.json"))

    /// Where the models are kept (nil: for the process only).
    let file: URL?
    /// "provider:model" of each, read from `file` on first use.
    private let refused = Locked<Set<String>?>(initialState: nil)

    /// The models kept in `file` (nil: for the process only: a test's, a self-test's).
    public init(file: URL?) {
        self.file = file
    }

    func omits(_ provider: Provider, model: String) -> Bool {
        refused.withLock { refused in
            let known = refused ?? Self.read(file)
            refused = known
            return known.contains(Self.key(provider, model))
        }
    }

    func remember(_ provider: Provider, model: String) {
        refused.withLock { refused in
            var known = refused ?? Self.read(file)
            guard known.insert(Self.key(provider, model)).inserted else { return }
            // What another process (allinoneime-cli) added meanwhile stays.
            known.formUnion(Self.read(file))
            refused = known
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            guard let file, let data = try? encoder.encode(known.sorted()) else { return }
            // A cache: kept in memory when it can't be written.
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    /// The models remembered, "provider:model", sorted (another process's added since too).
    public var models: [String] {
        refused.withLock { refused in
            let known = (refused ?? []).union(Self.read(file))
            refused = known
            return known.sorted()
        }
    }

    /// Every model remembered forgotten, here and in `file` (another process, the command line, as it next starts): each
    /// gets the temperature again, and one that still refuses it is asked again without it, once, and remembered again.
    public func forget() {
        refused.withLock { refused in
            refused = []
            if let file { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// One model remembered forgotten (Privacy → Learned…, Forget), here and in `file`; the others, another process's
    /// added since among them, stay.
    public func forget(_ provider: Provider, model: String) {
        refused.withLock { refused in
            var known = (refused ?? []).union(Self.read(file))
            guard known.remove(Self.key(provider, model)) != nil else { return }
            refused = known
            guard let file else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            if known.isEmpty {
                try? FileManager.default.removeItem(at: file)
            } else if let data = try? encoder.encode(known.sorted()) {
                try? data.write(to: file, options: .atomic)
            }
        }
    }

    private static func key(_ provider: Provider, _ model: String) -> String { provider.rawValue + ":" + model }

    private static func read(_ file: URL?) -> Set<String> {
        guard let file, let data = try? Data(contentsOf: file), let names = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(names)
    }

    /// The answer to a request that has a temperature: `send(false)` sends it as it is, `send(true)` without the
    /// temperature. A model that refused one before gets it without at once; else, refused for it before any answer came
    /// (`refuses`), the request goes again without it, once, and the model is remembered when that is answered. `key`:
    /// the one the request carries (`refuses`).
    func adapting(_ provider: Provider, model: String, key: String? = nil,
                  _ send: @escaping @Sendable (_ withoutTemperature: Bool) -> AsyncThrowingStream<BedrockStreamEvent, Error>)
        -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        if omits(provider, model: model) { return send(true) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                var without = false
                while true {
                    var answered = false
                    do {
                        for try await event in send(without) {
                            if without, !answered { self.remember(provider, model: model) }
                            answered = true
                            continuation.yield(event)
                        }
                        if without, !answered { self.remember(provider, model: model) }
                        continuation.finish()
                        return
                    } catch {
                        guard !without, !answered, !Task.isCancelled, Self.refuses(error, key: key) else {
                            continuation.finish(throwing: error)
                            return
                        }
                        without = true
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Whether `error` refused the request for its temperature, or for top_p, which some models won't take along with
    /// one: a validation error that names either. With an HTTP status, 400 or 422 (Bedrock's ValidationException, the
    /// Claude API's and OpenAI's invalid_request_error, a compatible service's bad request); in the stream, an error of a
    /// type that says so (Bedrock's validationException). Named as a word of its own, decided on the error as the server
    /// said it, whole: not a part of a longer word (`temperatureWE` in a session token), nor in an echo of the
    /// request's `key` longer than it (`sk-local-temperature-…`, `sk.local.temperature.proxy`; a key that is the word
    /// itself can't tell its echo from the word).
    static func refuses(_ error: Error, key: String? = nil) -> Bool {
        let status: Int?, type: String?, message: String
        if case let .http(code, kind, text)? = error as? BedrockError {
            (status, type, message) = (code, kind, text)
        } else if case let .stream(kind, text)? = error as? BedrockError {
            (status, type, message) = (nil, kind, text)
        } else if case let .http(_, code, kind, text)? = error as? ProviderError {
            (status, type, message) = (code, kind, text)
        } else if case let .stream(_, kind, text)? = error as? ProviderError {
            (status, type, message) = (nil, kind, text)
        } else {
            return false
        }
        guard names(in: message, outside: key) else { return false }
        if let status { return status == 400 || status == 422 }
        let kind = (type ?? "").lowercased()
        return ["validation", "invalid", "bad_request", "badrequest"].contains(where: kind.contains)
    }

    /// Whether `message` names the temperature or top_p as a word, not inside an echo of `key` longer than the word. A
    /// word: a run of ASCII letters, digits and `_` (any other character, `-` and Chinese too, is between words), so
    /// hyphenated prose ("temperature-related") names it; "top-p" is two words with the hyphen between. The message is
    /// as the server said it, not capped (`CredentialMask.capsLater`): an echo of the key is found whole.
    private static func names(in message: String, outside key: String?) -> Bool {
        var echoes: [Range<String.Index>] = []
        if let key, !key.isEmpty {
            var from = message.startIndex
            while let echo = message.range(of: key, range: from..<message.endIndex) {
                echoes.append(echo)
                from = message.index(after: echo.lowerBound)
            }
        }
        // Markdown's underscore emphasis (`_temperature_`) taken off a word's ends; one inside it stays (`top_p`).
        let words = message.split { !($0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_")) }.compactMap { (word: Substring) -> Substring? in
            guard let start = word.firstIndex(where: { $0 != "_" }), let last = word.lastIndex(where: { $0 != "_" }) else { return nil }
            return word[start...last]
        }
        let named: [Range<String.Index>] = words.indices.compactMap { index in
            let word = words[index], lower = word.lowercased()
            if ["temperature", "top_p", "topp"].contains(lower) { return word.startIndex..<word.endIndex }
            // "top-p": "top", a hyphen, then "p".
            guard lower == "top", index + 1 < words.count, case let next = words[index + 1], next.lowercased() == "p",
                  message[word.endIndex...].hasPrefix("-"), message.index(after: word.endIndex) == next.startIndex
            else { return nil }
            return word.startIndex..<next.endIndex
        }
        return named.contains { name in
            !echoes.contains { echo in
                echo.contains(name.lowerBound) && name.upperBound <= echo.upperBound
                    && message[echo].count > message[name].count
            }
        }
    }
}
