import Foundation

public struct CandidateRows: Equatable, Sendable {
    public static let shown = 5
    public var pages: [EngineSnapshot]
    public var current: Int
}

extension Composer {
    public var candidateRows: CandidateRows? { nil }

    public var candidatesExpanded: Bool { false }
}
