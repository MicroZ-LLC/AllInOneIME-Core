import Foundation

public final class StreamingSupport: Sendable {
    public static let shared = StreamingSupport()

    struct Backend: Hashable, Sendable {
        var host: String
        var path: String
        var model: String

        init?(_ settings: ProviderSettings) {
            let base = (settings.baseURL ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            guard let url = URL(string: base), let host = url.host?.lowercased() else { return nil }
            self.host = host + (url.port.map { ":\($0)" } ?? "")
            path = url.path
            model = settings.model ?? ""
        }
    }

    private static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")
    private let unstreamed = Locked<Set<Backend>>(initialState: [])

    public init() {}

    func skips(_ settings: ProviderSettings) -> Bool {
        guard let backend = Backend(settings) else { return false }
        return unstreamed.withLock { $0.contains(backend) }
    }

    private func remember(_ backend: Backend) {
        guard unstreamed.withLock({ $0.insert(backend).inserted }) else { return }
        Self.log.notice(
            "OpenAI-compatible API at \(backend.host), model \(backend.model): no answer to a streamed request; "
                + "asked without streaming until the app restarts")
    }

    func adapting(
        _ settings: ProviderSettings, key: String? = nil,
        _ send: @escaping @Sendable (_ streamed: Bool) -> AsyncThrowingStream<BedrockStreamEvent, Error>
    )
        -> AsyncThrowingStream<BedrockStreamEvent, Error>
    {
        guard let backend = Backend(settings) else { return send(true) }
        if unstreamed.withLock({ $0.contains(backend) }) { return send(false) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                var answered = false, held: [BedrockStreamEvent] = []
                do {
                    for try await event in send(true) {
                        if !answered, event.hasText {
                            answered = true
                            for earlier in held { continuation.yield(earlier) }
                        }
                        if answered { continuation.yield(event) } else { held.append(event) }
                    }
                    if !answered { for event in held { continuation.yield(event) } }
                    continuation.finish()
                } catch {
                    let unanswered = error as? UnansweredStream
                    let problem: Error? = unanswered == nil ? error : unanswered?.problem
                    guard !answered, !Task.isCancelled, Self.fallsBack(error, key: key) else {
                        continuation.finish(throwing: problem ?? error)
                        return
                    }
                    await self.again(
                        send(false), after: problem, remembering: unanswered == nil ? nil : backend, key: key,
                        to: continuation)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func again(
        _ answer: AsyncThrowingStream<BedrockStreamEvent, Error>, after problem: Error?, remembering backend: Backend?,
        key: String?, to continuation: AsyncThrowingStream<BedrockStreamEvent, Error>.Continuation
    ) async {
        do {
            var events: [BedrockStreamEvent] = []
            for try await event in answer { events.append(event) }
            let answered = events.contains { $0.hasText }
            if !answered, let problem {
                continuation.finish(throwing: problem)
                return
            }
            if answered, let backend { remember(backend) }
            for event in events { continuation.yield(event) }
            continuation.finish()
        } catch {
            continuation.finish(throwing: TemperatureSupport.refuses(error, key: key) ? error : problem ?? error)
        }
    }

    static func fallsBack(_ error: Error, key: String? = nil) -> Bool {
        if let unanswered = error as? UnansweredStream { return unanswered.problem.map { fallsBack($0, key: key) } ?? true }
        guard case .stream? = error as? ProviderError else { return false }
        return !TemperatureSupport.refuses(error, key: key)
    }
}

struct UnansweredStream: Error {
    var problem: ProviderError?
}

extension BedrockStreamEvent {
    var hasText: Bool {
        switch self {
        case let .textDelta(text), let .textReplaced(text): return !text.isEmpty
        case .messageStop, .metadata: return false
        }
    }
}
