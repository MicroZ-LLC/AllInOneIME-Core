import Foundation

extension Config {
    static func decodePanel(_ c: KeyedDecodingContainer<CodingKeys>, default d: Config) throws -> (CandidateArrangement, Bool, Bool) {
        let layout = (try? c.decodeIfPresent(CandidateArrangement.self, forKey: .candidateLayout)).flatMap { $0 } ?? d.candidateLayout
        return (
            layout, try c.decodeIfPresent(Bool.self, forKey: .keyHints) ?? d.keyHints,
            try c.decodeIfPresent(Bool.self, forKey: .textReplacements) ?? d.textReplacements
        )
    }

    func encodePanel(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(candidateLayout, forKey: .candidateLayout)
        if !keyHints { try c.encode(keyHints, forKey: .keyHints) }
        if !textReplacements { try c.encode(textReplacements, forKey: .textReplacements) }
    }
}

public enum CandidateArrangement: String, Codable, CaseIterable, Sendable {
    case vertical
    case horizontal
}
