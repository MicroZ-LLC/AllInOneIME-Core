import Foundation

extension QuestionChat {
    public static let defaultContextSize = 32_000

    public static func contextSize(_ provider: Provider, model: String, baseURL: String?) -> Int {
        let model = model.lowercased()
        if model.contains("claude") { return 200_000 }
        switch provider {
        case .gemini where model.hasPrefix("gemini"):
            return 1_000_000
        case .openai where model.hasPrefix("gpt-"):
            let host = baseURL.flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces))?.host?.lowercased() }
            return host == "api.openai.com" ? 128_000 : defaultContextSize
        default:
            return defaultContextSize
        }
    }

    public static func contextSize(_ agent: SessionAgent) -> Int {
        switch agent {
        case .claude, .kiro: return contextSize(.anthropic, model: "claude", baseURL: nil)
        case .codex: return contextSize(.openai, model: "gpt-", baseURL: "https://api.openai.com/v1")
        case .antigravity: return contextSize(.gemini, model: "gemini", baseURL: nil)
        }
    }

    static let keptHead = 120
    static let keptTail = 60
    static let cut = " … "

    static func estimatedTokens(_ request: ConverseRequest) -> Int {
        AppleModel.estimatedTokens(request.system.map(\.text).joined(separator: "\n\n"))
            + request.messages.reduce(0) { $0 + AppleModel.estimatedTokens($1.content.map(\.text).joined()) }
    }

    static func shortened(_ message: ConverseRequest.Message) -> ConverseRequest.Message {
        let text = message.content.map(\.text).joined()
        guard text.count > keptHead + keptTail + cut.count else { return message }
        var out = message
        out.content = [.init(String(text.prefix(keptHead)) + cut + String(text.suffix(keptTail)))]
        return out
    }

    public static func fitting(_ request: ConverseRequest, contextSize: Int, answerRoom: Int) -> (request: ConverseRequest, shortened: Bool) {
        let budget = contextSize - answerRoom
        guard estimatedTokens(request) > budget, let question = request.messages.last, request.messages.count >= 3 else {
            return (request, false)
        }
        func fits(_ messages: [ConverseRequest.Message]) -> Bool {
            var candidate = request
            candidate.messages = messages + [question]
            return estimatedTokens(candidate) <= budget
        }
        let earlier = Array(request.messages.dropLast())
        var first = Array(earlier.prefix(2)), later = Array(earlier.dropFirst(2))
        if !fits(first), first.count == 2 { first[1] = shortened(first[1]) }
        var out = request
        guard fits(first) else {
            out.messages = [question]
            return (out, true)
        }
        var kept: [ConverseRequest.Message] = []
        while later.count >= 2, fits(first + later.suffix(2) + kept) {
            kept = later.suffix(2) + kept
            later.removeLast(2)
        }
        out.messages = first + kept + [question]
        return (out, true)
    }

    public static func providerFit(_ request: ConverseRequest, contextSize: Int = defaultContextSize,
                                   maxTokens: Int) -> (request: ConverseRequest, shortened: Bool) {
        fitting(request, contextSize: contextSize, answerRoom: min(maxTokens, contextSize / 4))
    }

    public static func fit(_ request: ConverseRequest, provider: Provider, model: String = "", baseURL: String? = nil,
                           appleContextSize: @autoclosure () -> Int, maxTokens: Int) -> (request: ConverseRequest, shortened: Bool) {
        guard provider != .apple else { return fit(request, contextSize: appleContextSize(), maxTokens: maxTokens) }
        return providerFit(request, contextSize: contextSize(provider, model: model, baseURL: baseURL), maxTokens: maxTokens)
    }

    public static func fitting(_ missing: [Round], question: String, contextSize: Int) -> (rounds: [Round], shortened: Bool) {
        let messages = missing.flatMap { [ConverseRequest.Message(role: "user", text: $0.question), .init(role: "assistant", text: $0.answer)] }
        let request = ConverseRequest(system: [], messages: messages + [.init(role: "user", text: question)],
                                      inferenceConfig: .init(maxTokens: nil, temperature: nil), additionalModelRequestFields: nil)
        let (fitted, shortened) = fitting(request, contextSize: contextSize, answerRoom: contextSize / 2)
        let kept = fitted.messages.dropLast().map { $0.content.map(\.text).joined() }
        let rounds = stride(from: 0, to: kept.count - 1, by: 2).map { Round(question: kept[$0], answer: kept[$0 + 1]) }
        return (rounds, shortened)
    }

    public static func fit(_ request: ConverseRequest, contextSize: Int, maxTokens: Int) -> (request: ConverseRequest, shortened: Bool) {
        var out = request
        let room = min(maxTokens, AppleModel.answerRoom, contextSize / 3)
        func fits() -> Bool { estimatedTokens(out) + room <= contextSize }
        var shortened = false
        for index in out.messages.indices.dropLast() where !fits() && out.messages[index].role == "assistant" {
            let cut = Self.shortened(out.messages[index])
            guard cut != out.messages[index] else { continue }
            out.messages[index] = cut
            shortened = true
        }
        let fitted = fitting(out, contextSize: contextSize, answerRoom: room)
        return (fitted.request, shortened || fitted.shortened)
    }
}
