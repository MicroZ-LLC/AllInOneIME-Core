@testable import AllInOneIMECore

extension ReplyParser {
    @_disfavoredOverload
    static func parse(_ text: String, isFinal: Bool, request: some Sequence<String>) -> [CandidateLine] {
        parse(text, isFinal: isFinal)
    }
}
