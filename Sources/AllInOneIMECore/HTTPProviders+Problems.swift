import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension HTTPProviders {
    static func streamObject(fromData payload: String, provider: Provider) throws -> [String: Any] {
        guard let object = try? OutsideJSON.object(with: Data(payload.utf8)) as? [String: Any] else {
            throw ProviderError.invalidResponse(provider, BedrockClient.capped(payload, 200))
        }
        if let problem = problem(in: object, provider: provider) { throw problem }
        return object
    }

    static func problem(in object: [String: Any], provider: Provider) -> ProviderError? {
        if let error = object["error"] as? [String: Any] {
            if provider == .hosted, let type = errorType(error), hostedRefusals.contains(type) { return .refused(.hosted) }
            return .stream(
                provider: provider, type: BedrockClient.capped(errorType(error) ?? "error", 100),
                message: BedrockClient.capped(error["message"] as? String ?? ""))
        }
        guard provider == .openai else { return nil }
        if let message = object["error"] as? String {
            return .stream(provider: provider, type: "error", message: BedrockClient.capped(message))
        }
        guard object["choices"] == nil else { return nil }
        func text(_ key: String) -> String? { (object[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        let status = ((object["status"] as? Int) ?? (object["status"] as? String).flatMap { Int($0) }).flatMap { $0 >= 400 ? $0 : nil }
        let title = text("title"), detail = text("detail") ?? text("message")
        guard status != nil || title != nil || detail != nil else { return nil }
        return .stream(
            provider: provider, type: BedrockClient.capped(status.map(String.init) ?? title ?? "error", 100),
            message: BedrockClient.capped(detail ?? title ?? ""))
    }

    static func secret(of request: URLRequest) -> String? {
        let bearer = request.value(forHTTPHeaderField: "Authorization").map { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : $0 }
        guard let key = request.value(forHTTPHeaderField: "x-api-key") ?? request.value(forHTTPHeaderField: "x-goog-api-key") ?? bearer,
            !key.isEmpty
        else { return nil }
        return key
    }

    static func hiding(_ secret: String?, in text: String) -> String {
        guard let secret, secret.count >= CredentialMask.least, text.contains(secret) else { return text }
        return text.replacingOccurrences(of: secret, with: "***")
    }

    static func hiding(_ secret: String?, in body: [UInt8]) -> [UInt8] {
        let text = String(decoding: body, as: UTF8.self), hidden = hiding(secret, in: text)
        return hidden == text ? body : Array(hidden.utf8)
    }

    static func events(fromData payload: String, provider: Provider, hiding secret: String?) throws -> [BedrockStreamEvent] {
        do {
            return try events(fromData: payload, provider: provider)
        } catch {
            let hidden = hiding(secret, in: payload)
            guard hidden != payload else { throw error }
            return try events(fromData: hidden, provider: provider)
        }
    }
}

struct StreamCheck {
    let provider: Provider
    let secret: String?
    let json: Bool
    private var lines: [String] = []
    private var size = 0
    private var chunks = false
    private var answered = false
    private var cutOff = false
    private var limit: Int { json ? WholeAnswer.limit : 64 * 1024 }

    init(provider: Provider, secret: String?, json: Bool) {
        self.provider = provider
        self.secret = secret
        self.json = json
    }

    var unanswered: Bool { chunks && !answered && !cutOff }

    mutating func read(payload: String, events: [BedrockStreamEvent]) {
        guard provider == .openai else { return }
        (lines, size) = ([], 0)
        chunks = chunks || payload.contains(#""choices""#)
        answered = answered || events.contains { $0.hasText }
        cutOff = cutOff || events.contains(.messageStop(reason: "max_tokens"))
    }

    mutating func read(line: String) throws -> [BedrockStreamEvent] {
        guard provider == .openai else { return [] }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !lines.isEmpty || trimmed.hasPrefix("{") else { return [] }
        lines.append(line)
        size += line.utf8.count
        guard size <= limit else {
            (lines, size) = ([], 0)
            return []
        }
        guard trimmed.hasSuffix("}") else { return [] }
        let body = lines.joined(separator: "\n"), text = HTTPProviders.hiding(secret, in: body)
        guard let object = (try? OutsideJSON.object(with: Data(text.utf8))) as? [String: Any] else { return [] }
        (lines, size) = ([], 0)
        if let problem = HTTPProviders.problem(in: object, provider: provider) { throw problem }
        guard json, object["choices"] != nil else { return [] }
        return try WholeAnswer.events(fromBody: Array(body.utf8), provider: provider, hiding: secret)
    }
}
