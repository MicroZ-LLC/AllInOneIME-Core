import Foundation

extension Converter {
    static func withScreenshots(_ turns: [Refinement.Turn], _ conversation: QuestionConversation?) -> [Refinement.Turn] {
        withScreenshotsAndLayers(turns, conversation).turns
    }

    static func withScreenshotsAndLayers(_ turns: [Refinement.Turn], _ conversation: QuestionConversation?)
        -> (turns: [Refinement.Turn], escapedLayers: [[NSRange]])
    {
        guard let attachments = conversation?.attachments, !attachments.isEmpty else {
            return (turns, Array(repeating: [], count: turns.count))
        }
        var outTurns: [Refinement.Turn] = []
        var outLayers: [[NSRange]] = []
        for (index, turn) in turns.enumerated() {
            if let attachment = attachments[index + 1] {
                var updated = turn
                let built = Prompt.withScreenshotWithLayers(
                    turn.instruction, attachment.text, undatedChat: attachment.undatedChat)
                updated.instruction = built.text
                outTurns.append(updated)
                outLayers.append(built.escapedLayers)
            } else {
                outTurns.append(turn)
                outLayers.append([])
            }
        }
        return (outTurns, outLayers)
    }

    static func hideCommandInputs(
        _ input: String, inputLayers: [NSRange], ownPrompts: [String], turns: [Refinement.Turn],
        turnEscapedLayers: [[NSRange]], missing: [QuestionChat.Round], chat: Bool,
        redaction: inout Redaction?
    ) -> (sent: String, last: String, missing: [QuestionChat.Round]) {
        let promptInputs = [PromptText(input, escapedLayers: inputLayers)] + ownPrompts.map { PromptText($0) }
        let sent = redaction?.hide(promptInputs).first ?? input
        let last =
            hideTurns(
                turns, turnEscapedLayers: turnEscapedLayers, with: &redaction,
                wrap: chat ? { $0 } : Prompt.refineMessage) ?? sent
        var layered = Array(zip(QuestionChat.rounds(first: input, turns: turns, latest: nil), [inputLayers] + turnEscapedLayers))
        let rounds = missing.map { round in
            var layers: [NSRange] = []
            if let index = layered.firstIndex(where: { $0.0 == round }) {
                layers = layered[index].1
                layered.removeSubrange(...index)
            }
            return QuestionChat.Round(
                question: redaction?.hide(round.question, escapedLayers: layers) ?? round.question,
                answer: redaction?.hide(round.answer) ?? round.answer)
        }
        return (sent, last, rounds)
    }

    static func hiddenAndImages(_ redaction: Redaction?, _ conversation: QuestionConversation?) -> (Int, [Int: PromptImage]) {
        let hidden = redaction?.count ?? 0
        return (hidden, images(conversation, hidden: hidden))
    }

    static func images(_ conversation: QuestionConversation?, hidden: Int) -> [Int: PromptImage] {
        guard hidden == 0 else { return [:] }
        return conversation?.attachments.compactMapValues(\.image) ?? [:]
    }

    static func attaching(_ images: [Int: PromptImage], to request: ConverseRequest, config: Config) -> ConverseRequest {
        let provider = config.provider, settings = config.settings(for: provider)
        guard !images.isEmpty, provider.seesImages(model: settings.model ?? "", baseURL: settings.baseURL) else { return request }
        var request = request
        var round = 0
        for index in request.messages.indices where request.messages[index].role == "user" {
            if let image = images[round] { request.messages[index].images = [image] }
            round += 1
        }
        return request
    }

    static func imagesKey(_ images: [Int: PromptImage]) -> String {
        images.isEmpty ? "" : "|images:" + images.keys.sorted().compactMap { images[$0]?.fingerprint }.joined(separator: ",")
    }

    static func layersKey(_ layers: [[NSRange]]) -> String {
        guard layers.contains(where: { !$0.isEmpty }) else { return "" }
        return "|layers:" + layers.map { $0.map { "\($0.location)+\($0.length)" }.joined(separator: ",") }.joined(separator: ";")
    }
}

extension HTTPProviders {
    static func anthropicMessage(_ message: ConverseRequest.Message) -> [String: Any] {
        let text = message.content.map(\.text).joined()
        guard !message.images.isEmpty else { return ["role": message.role, "content": text] }
        let images: [[String: Any]] = message.images.map {
            ["type": "image", "source": ["type": "base64", "media_type": $0.mediaType, "data": $0.base64]]
        }
        return ["role": message.role, "content": images + [["type": "text", "text": text]]]
    }

    static func geminiParts(_ message: ConverseRequest.Message) -> [[String: Any]] {
        message.images.map { ["inline_data": ["mime_type": $0.mediaType, "data": $0.base64]] } + message.content.map { ["text": $0.text] }
    }

    static func openAIMessage(_ message: ConverseRequest.Message, images sendsImages: Bool) -> [String: Any] {
        let text = message.content.map(\.text).joined()
        guard sendsImages, !message.images.isEmpty else { return ["role": message.role, "content": text] }
        let images: [[String: Any]] = message.images.map { ["type": "image_url", "image_url": ["url": $0.dataURL]] }
        return ["role": message.role, "content": images + [["type": "text", "text": text]]]
    }
}
