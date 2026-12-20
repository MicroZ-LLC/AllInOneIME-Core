import Foundation

public protocol TextRecognizer: Sendable {
    func prepare(languages: [String]) async
    func recognize(image: Data, languages: [String]) async throws -> [RecognizedLine]
    func downscaled(_ image: Data, longSide: Int) -> PromptImage?
}

extension TextRecognizer {
    public func prepare(languages: [String]) async {}
    public func downscaled(_ image: Data, longSide: Int) -> PromptImage? { nil }
}

public struct RecognizedLine: Equatable, Sendable {
    public var text: String
    public var box: CGRect
    public var confidence: Double

    public init(text: String, box: CGRect, confidence: Double) {
        self.text = text
        self.box = box
        self.confidence = confidence
    }
}

public struct UnsupportedTextRecognizer: TextRecognizer {
    public init() {}
    public func recognize(image: Data, languages: [String]) async throws -> [RecognizedLine] {
        throw ScreenText.Problem.unsupported
    }
}
