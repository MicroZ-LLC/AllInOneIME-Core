import Foundation

public struct PromptImage: Hashable, Sendable {
    public var data: Data
    public var mediaType: String

    public static let longSide = 1568

    public init(data: Data, mediaType: String) {
        self.data = data
        self.mediaType = mediaType
    }

    public var base64: String { data.base64EncodedString() }

    public var format: String { mediaType == "image/png" ? "png" : "jpeg" }

    public var dataURL: String { "data:\(mediaType);base64,\(base64)" }

    public var fingerprint: String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}

extension Provider {
    public func seesImages(model: String, baseURL: String?) -> Bool {
        switch self {
        case .anthropic, .gemini: return true
        case .openai:
            let host = baseURL.flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces))?.host?.lowercased() }
            return host == "api.openai.com"
        case .bedrock:
            let model = model.lowercased()
            let textOnlyClaude = ["claude-v2", "claude-instant", "claude-3-5-haiku"].contains { model.contains($0) }
            return (model.contains("anthropic.") && !textOnlyClaude) || (model.contains("amazon.nova-") && !model.contains("nova-micro"))
        case .hosted, .apple: return false
        }
    }
}

extension QuestionConversation {
    public struct Attachment: Hashable, Sendable {
        public var text: String
        public var image: PromptImage?
        public var undatedChat: Bool

        public init(text: String, image: PromptImage?, undatedChat: Bool = false) {
            self.text = text
            self.image = image
            self.undatedChat = undatedChat
        }
    }

    public init(web: SessionWeb, attachments: [Int: Attachment]) {
        self.init(web: web)
        self.attachments = attachments
    }
}

extension ClaudeSession {
    public static func userMessage(_ text: String, images: [PromptImage]) -> Data {
        guard !images.isEmpty else { return userMessage(text) }
        let blocks: [[String: Any]] = images.map {
            ["type": "image", "source": ["type": "base64", "media_type": $0.mediaType, "data": $0.base64]]
        }
        return line(["type": "user", "message": ["role": "user", "content": blocks + [["type": "text", "text": text]]]])
    }
}

extension SessionDriver {
    func message(_ text: String) -> [Data] { message(text, images: []) }
}

extension Config {
    public var questionsSeeImages: Bool {
        if questionSessionAgent != nil { return true }
        let settings = settings(for: provider)
        return provider.seesImages(model: settings.model ?? "", baseURL: settings.baseURL)
    }
}

extension ScreenText {
    var isUndatedChat: Bool { transcript.labelled && MessageDates.note(on: transcript.text) != nil }

    public static func recognizeWithImage(_ image: Data, with recognizer: any TextRecognizer, languages: [String],
                                   timeout: TimeInterval = ScreenText.timeout) async throws -> (ScreenText?, PromptImage?) {
        try await firstOf(seconds: timeout) {
            async let small = SessionTasks.offThePool { recognizer.downscaled(image, longSide: PromptImage.longSide) }
            do {
                let text = try await recognize(image, with: recognizer, languages: languages, timeout: timeout)
                return (text, await small)
            } catch Problem.noText {
                guard let small = await small else { throw Problem.noText }
                return (nil, small)
            }
        }
    }
}
