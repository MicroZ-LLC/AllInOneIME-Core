import Foundation

public struct Refinement: Equatable, Sendable {
    public enum Request: Equatable, Sendable {
        case writing(Command?, input: String)
        case command(Command, input: String)
    }

    public struct Turn: Equatable, Sendable {
        public var answer: ConversionResult
        public var instruction: String

        public init(answer: ConversionResult, instruction: String) {
            self.answer = answer
            self.instruction = instruction
        }
    }

    public var request: Request
    public var turns: [Turn]
    public var fresh: Bool

    public init(request: Request, turns: [Turn], fresh: Bool = false) {
        self.request = request
        self.turns = turns
        self.fresh = fresh
    }

    public static let maxInstructionLength = 200
}
