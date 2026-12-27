import Foundation

extension Converter {
    func aiText(_ command: Command, _ text: String, mode: WritingMode?, config: Config, plugins: [String] = []) -> (
        mode: WritingMode?, text: String
    ) {
        guard let preset = command.preset else { return (nil, text) }
        var (parsed, rest) =
            mode.map { ($0, text) }
            ?? WritingMode.parse(
                command, text, trigger: config.triggerWhileOn, offered: config.offeredPresetName(preset.other, plugins: plugins))
        if parsed == .improve, config.improveTranslates { parsed = .both }
        return (parsed, rest)
    }

    func aiSpec(
        _ command: Command, _ text: String, mode: WritingMode?, config: Config, redaction: Redaction?,
        plugins: [String] = []
    ) -> AICommand.Spec {
        guard command.preset != nil, let mode else { return AICommand.spec(command, text: text, config: config) }
        return AICommand.spec(mode, text: text, config: config, plugins: plugins) { [loadJargon] config in
            loadJargon(config).filter { redaction?.allows($0) ?? true }
        }
    }

    func followedQuestionSession(_ config: Config) -> ClaudeSessionManager? {
        questionSessionsFollow(config)
        return questionSession(config)
    }

    static func commandRequest(
        _ command: Command, spec: AICommand.Spec?, input: String, turns: [Refinement.Turn], chat: Bool,
        guide: String?, config: Config
    ) -> ConverseRequest {
        if let spec {
            guard chat else { return AICommand.request(spec, input: input, config: config) }
            let rounds = Array(QuestionChat.rounds(first: input, turns: turns, latest: nil).dropLast())
            return AICommand.request(spec, rounds: rounds, instruction: turns.last?.instruction ?? "", config: config)
        }
        if chat { return QuestionChat.request(first: input, turns: turns, config: config, guide: guide) }
        return turns.isEmpty
            ? Prompt.commandRequest(command, input: input, config: config, guide: guide)
            : Prompt.commandRefineRequest(command, input: input, config: config, turns: turns)
    }

    static func told(_ yourName: String, _ request: ConverseRequest) -> ConverseRequest {
        guard let line = Prompt.yourName(yourName) else { return request }
        var told = request
        told.system.append(.init(line))
        return told
    }

    static func ownPrompts(_ command: Command, mode: WritingMode?, config: Config) -> [String] {
        command.custom?.prompt.map { [$0] } ?? mode.map { AICommand.prompts($0, config: config) } ?? []
    }

    static func sessionMessage(_ spec: AICommand.Spec?, question: String, redaction: Redaction?) -> String? {
        spec.map { spec in
            let message = AICommand.sessionMessage(spec, question: question)
            return redaction?.scrub(message) ?? message
        }
    }

    static func whole(_ text: String, ai: Bool, stopReason: String?) -> String? {
        let kept = ai ? AICommand.whole(cleaned(text).joined(separator: "\n"), cutOff: stopReason == "max_tokens") : text
        return kept.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : kept
    }
}
