import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HTTPProviders {
    static let thinkingHeadroom = 4096

    static let fallbackModels: Set<String> = ["claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"]
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    public static func host(of settings: ProviderSettings) -> String? {
        let base = (settings.baseURL ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return URL(string: base)?.host?.lowercased()
    }

    static func isLoopback(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host == "::1" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { UInt8($0) != nil }
    }

    static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host.hasSuffix(".local") || host == "::1" { return true }
        if host.hasPrefix("fc") || host.hasPrefix("fd") || host.hasPrefix("fe80:") { return host.contains(":") }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, host.split(separator: ".").count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (127, _), (10, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }

    public static func makeRequest(
        _ body: ConverseRequest, provider: Provider, settings: ProviderSettings,
        key: String, maxTokens: Int, timeout: TimeInterval, hostedPath: HostedService.Path = .chat
    ) throws -> URLRequest {
        let model = settings.model ?? ""
        if model.isEmpty, provider != .hosted { throw ProviderError.missingModel(provider) }
        let base = (settings.baseURL ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let system = body.system.map(\.text).joined(separator: "\n\n")
        let effort = settings.effortToSend
        let thinking = provider == .anthropic ? body.additionalModelRequestFields?.thinking : nil
        var headers = ["Content-Type": "application/json", "Accept": "text/event-stream"]
        let path: String
        var json: [String: Any]
        switch provider {
        case .anthropic:
            path = "/v1/messages"
            headers["x-api-key"] = key
            headers["anthropic-version"] = "2023-06-01"
            json = [
                "model": model,
                "max_tokens": maxTokens + (effort == nil || thinking != nil ? 0 : thinkingHeadroom),
                "stream": true,
                "system": system,
                "messages": body.messages.map(anthropicMessage),
            ]
            if let effort { json["output_config"] = ["effort": effort] }
            if let thinking { json["thinking"] = ["type": thinking.type] }
            if fallbackModels.contains(model) {
                headers["anthropic-beta"] = fallbackBeta
                json["fallbacks"] = "default"
            }
        case .gemini:
            guard let encoded = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
                throw ProviderError.missingModel(provider)
            }
            path = "/v1beta/models/\(encoded):streamGenerateContent?alt=sse"
            headers["x-goog-api-key"] = key
            var generation: [String: Any] = ["maxOutputTokens": maxTokens + (effort == nil ? 0 : thinkingHeadroom)]
            if let effort { generation["thinkingConfig"] = ["thinkingLevel": effort] }
            if let t = settings.temperature { generation["temperature"] = t }
            json = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": body.messages.map {
                    ["role": $0.role == "assistant" ? "model" : "user", "parts": geminiParts($0)]
                },
                "generationConfig": generation,
            ]
        case .openai:
            path = "/chat/completions"
            headers["Authorization"] = "Bearer \(key)"
            json = [
                "model": model,
                "stream": true,
                "messages": [["role": "system", "content": system]]
                    + body.messages.map { openAIMessage($0, images: provider.seesImages(model: model, baseURL: settings.baseURL)) },
            ]
            json[base.lowercased().contains("api.openai.com") ? "max_completion_tokens" : "max_tokens"] = maxTokens
            if let effort { json["reasoning_effort"] = effort }
        case .hosted:
            path = hostedPath.rawValue
            headers["Authorization"] = "Bearer \(key)"
            json = [
                "system": body.system.map { ["text": $0.text] },
                "messages": body.messages.map { ["role": $0.role, "content": $0.content.map { ["text": $0.text] }] },
                "inferenceConfig": ["maxTokens": maxTokens],
            ]
            if let t = body.inferenceConfig.temperature { json["inferenceConfig"] = ["maxTokens": maxTokens, "temperature": t] }
        case .bedrock, .apple:
            throw ProviderError.invalidResponse(provider, "not an HTTP provider")
        }
        if provider != .gemini, provider != .hosted, let t = settings.temperature { json["temperature"] = t }
        guard let url = URL(string: base + path), let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
            let host = url.host
        else {
            throw ProviderError.invalidBaseURL(settings.baseURL ?? "")
        }
        guard scheme == "https" || isLocal(host) else { throw ProviderError.insecureBaseURL(settings.baseURL ?? "") }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    static func events(fromData payload: String, provider: Provider) throws -> [BedrockStreamEvent] {
        let object = try streamObject(fromData: payload, provider: provider)
        switch provider {
        case .anthropic:
            switch object["type"] as? String {
            case "content_block_delta":
                let delta = object["delta"] as? [String: Any]
                guard delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String else { return [] }
                return [.textDelta(text)]
            case "message_start":
                let usage = (object["message"] as? [String: Any])?["usage"] as? [String: Any]
                return (usage?["input_tokens"] as? Int).map { [.metadata(latencyMs: nil, inputTokens: $0, outputTokens: nil)] } ?? []
            case "message_delta":
                let written = ((object["usage"] as? [String: Any])?["output_tokens"] as? Int)
                    .map { BedrockStreamEvent.metadata(latencyMs: nil, inputTokens: nil, outputTokens: $0) }
                guard let reason = (object["delta"] as? [String: Any])?["stop_reason"] as? String else { return written.map { [$0] } ?? [] }
                if reason == "refusal" { throw ProviderError.refused(provider) }
                return (written.map { [$0] } ?? []) + [.messageStop(reason: reason)]
            default:
                return []
            }
        case .gemini:
            if (object["promptFeedback"] as? [String: Any])?["blockReason"] != nil { throw ProviderError.refused(provider) }
            guard let candidate = (object["candidates"] as? [[String: Any]])?.first else { return [] }
            let parts = (candidate["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            var events = parts.compactMap { part -> BedrockStreamEvent? in
                guard part["thought"] as? Bool != true, let text = part["text"] as? String else { return nil }
                return .textDelta(text)
            }
            if let usage = object["usageMetadata"] as? [String: Any] {
                events.append(
                    .metadata(
                        latencyMs: nil, inputTokens: usage["promptTokenCount"] as? Int,
                        outputTokens: usage["candidatesTokenCount"] as? Int))
            }
            if let reason = candidate["finishReason"] as? String {
                if ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII"].contains(reason) { throw ProviderError.refused(provider) }
                events.append(.messageStop(reason: reason == "STOP" ? "stop" : "max_tokens"))
            }
            return events
        case .openai:
            let usage = (object["usage"] as? [String: Any]).map {
                BedrockStreamEvent.metadata(
                    latencyMs: nil, inputTokens: $0["prompt_tokens"] as? Int, outputTokens: $0["completion_tokens"] as? Int)
            }
            guard let choice = (object["choices"] as? [[String: Any]])?.first else { return usage.map { [$0] } ?? [] }
            var events: [BedrockStreamEvent] = []
            if let text = (choice["delta"] as? [String: Any])?["content"] as? String, !text.isEmpty {
                events.append(.textDelta(text))
            }
            if let reason = choice["finish_reason"] as? String {
                if reason == "content_filter" { throw ProviderError.refused(provider) }
                events.append(.messageStop(reason: reason == "length" ? "max_tokens" : reason))
            }
            return events
        case .hosted:
            if let text = object["text"] as? String { return [.textDelta(text)] }
            if let stop = object["stop"] as? String { return [.messageStop(reason: stop)] }
            return []
        case .bedrock, .apple:
            return []
        }
    }

    static func httpError(provider: Provider, status: Int, body: [UInt8]) -> ProviderError {
        if provider == .hosted, status == 401 { return .signedOut }
        if provider == .hosted, status == 402 { return .quotaExhausted }
        let object = try? OutsideJSON.object(with: Data(body)) as? [String: Any]
        let error = object?["error"] as? [String: Any]
        if provider == .hosted, status == 502, let type = error.flatMap(errorType), hostedRefusals.contains(type) {
            return .refused(.hosted)
        }
        let message =
            error?["message"] as? String ?? object?["message"] as? String
            ?? String(decoding: body.prefix(BedrockClient.rawBytes), as: UTF8.self)
        return .http(
            provider: provider, status: status, type: error.flatMap(errorType).map { BedrockClient.capped($0, 100) },
            message: BedrockClient.capped(message))
    }

    static let hostedRefusals: Set<String> = ["OpenAIcontent_filter", "OpenAIBlocked", "GeminiBlocked"]

    static func errorType(_ error: [String: Any]) -> String? {
        error["type"] as? String ?? error["status"] as? String ?? (error["code"]).map { "\($0)" }
    }
}

enum SSEStream {
    static let afterStop: TimeInterval = 1

    static func events(
        _ request: URLRequest, provider: Provider, session: URLSession, warmth: ConnectionWarmth? = nil,
        throwingUnanswered: Bool = false, masking: Bool = true, open: @escaping HTTPStream.Open = HTTPStream.unredirected
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        let secret = masking ? HTTPProviders.secret(of: request) : nil
        return taskStream(hiding: masking ? CredentialMask(secret) : nil, cappingLater: true) { continuation in
            let (bytes, response) = try await open(request, session)
            guard let http = response as? HTTPURLResponse else {
                throw ProviderError.invalidResponse(provider, "not an HTTP response")
            }
            guard http.statusCode == 200 else {
                var body = [UInt8]()
                for try await byte in bytes {
                    body.append(byte)
                    if body.count >= 64 * 1024 { break }
                }
                throw HTTPProviders.httpError(
                    provider: provider, status: http.statusCode,
                    body: HTTPProviders.hiding(secret, in: body))
            }
            warmth?.answered(request.url)
            var check = StreamCheck(provider: provider, secret: secret, json: http.mimeType == "application/json")
            try await read(
                bytes, provider: provider, secret: secret, check: &check,
                throwingUnanswered: throwingUnanswered, into: continuation)
            if throwingUnanswered, check.unanswered { throw UnansweredStream() }
        }
    }

    static func shouldIgnore(_ error: any Error, ended: Bool) -> Bool {
        ended && (error as? URLError)?.code == .cancelled
    }

    private static func read(
        _ bytes: HTTPStream.Body, provider: Provider, secret: String?, check: inout StreamCheck,
        throwingUnanswered: Bool,
        into continuation: AsyncThrowingStream<BedrockStreamEvent, Error>.Continuation
    ) async throws {
        let stopped = StreamEnd(bytes)
        defer { stopped.disarm() }
        var lines = bytes.lines.makeAsyncIterator()
        do {
            while let line = try await lines.next() {
                let events: [BedrockStreamEvent]
                if line.hasPrefix("data:") {
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload.isEmpty { continue }
                    if payload == "[DONE]" { break }
                    events = try HTTPProviders.events(fromData: payload, provider: provider, hiding: secret)
                    check.read(payload: payload, events: events)
                    if events.isEmpty, provider == .anthropic, HTTPProviders.isMessageStop(payload) { break }
                } else {
                    do {
                        events = try check.read(line: line)
                    } catch let problem as ProviderError where throwingUnanswered {
                        throw UnansweredStream(problem: problem)
                    }
                }
                for event in events { continuation.yield(event) }
                if events.contains(where: \.isStop) { stopped.arm() }
            }
        } catch let error where shouldIgnore(error, ended: stopped.ended) {
            guard let rest = lines.partial, !rest.hasPrefix("data:") else { return }
            do {
                for event in try check.read(line: rest) { continuation.yield(event) }
            } catch let problem as ProviderError where throwingUnanswered {
                throw UnansweredStream(problem: problem)
            }
        }
    }
}

private final class StreamEnd: Sendable {
    private let body: HTTPStream.Body
    private let state = Locked<(timer: DispatchWorkItem?, ended: Bool)>(initialState: (nil, false))

    init(_ body: HTTPStream.Body) {
        self.body = body
    }

    var ended: Bool { state.withLock { $0.ended } }

    func arm() {
        state.withLock { state in
            guard state.timer == nil else { return }
            let timer = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.state.withLock { $0.ended = true }
                self.body.cancel()
            }
            state.timer = timer
            DispatchQueue.global().asyncAfter(deadline: .now() + SSEStream.afterStop, execute: timer)
        }
    }

    func disarm() {
        state.withLock {
            $0.timer?.cancel()
            $0.timer = nil
        }
    }
}

extension BedrockStreamEvent {
    var isStop: Bool {
        if case .messageStop = self { return true }
        return false
    }
}

extension HTTPProviders {
    static func isMessageStop(_ payload: String) -> Bool {
        let object = try? OutsideJSON.object(with: Data(payload.utf8)) as? [String: Any]
        return object?["type"] as? String == "message_stop"
    }
}
