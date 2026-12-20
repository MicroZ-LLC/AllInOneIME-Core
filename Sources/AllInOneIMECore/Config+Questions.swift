import Foundation

extension Config {
    static func questionContinueIn(in c: KeyedDecodingContainer<CodingKeys>) -> [ChatHandoff.Destination]? {
        (try? c.decodeIfPresent([String].self, forKey: .questionContinueIn)).flatMap { $0 }?
            .compactMap(ChatHandoff.Destination.init(rawValue:))
    }

    static func questionBackend(in c: KeyedDecodingContainer<CodingKeys>) -> QuestionBackend? {
        (try? c.decodeIfPresent(String.self, forKey: .questionBackend)).flatMap { $0 }
            .flatMap(QuestionBackend.init(file:)).flatMap { $0 == .provider ? nil : $0 }
    }

    func encodeQuestions(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(rememberQuestions, forKey: .rememberQuestions)
        try c.encodeIfPresent(questionContinueIn, forKey: .questionContinueIn)
        try c.encodeIfPresent(questionBackend, forKey: .questionBackend)
        try c.encodeIfPresent(sessionMCP.isEmpty ? nil : sessionMCP, forKey: .sessionMCP)
    }
}
