import Foundation

extension Config {
    static func decodeFront(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) throws -> (Bool, String) {
        (
            try c.decodeIfPresent(Bool.self, forKey: .agentPageContext) ?? d.agentPageContext,
            try c.decodeIfPresent(String.self, forKey: .yourName) ?? d.yourName
        )
    }

    func encodeFront(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(agentPageContext, forKey: .agentPageContext)
        if !yourName.isEmpty { try c.encode(yourName, forKey: .yourName) }
    }
}
