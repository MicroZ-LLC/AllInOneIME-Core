import Foundation

extension Autocomplete {
    public struct Answer: Equatable, Sendable {
        public var text: String?
        public var before: String
        public var route: Route
        public var inputTokens: Int?
        public var outputTokens: Int?
        public var messages: Int
        var fixes: [TypingFix] = []
        var value: String?

        public init(text: String?, before: String, route: Route, inputTokens: Int? = nil, outputTokens: Int? = nil, messages: Int = 0) {
            self.text = text
            self.before = before
            self.route = route
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.messages = messages
        }
    }
}
