import Foundation

public enum RewriteCheck {
    public enum Kind: String, CaseIterable, Sendable { case time, date, number, address, name }

    public struct Fact: Equatable, Sendable {
        public var kind: Kind
        public var written: String
        public var range: Range<Int>
    }

    public struct Warning: Equatable, Sendable {
        public var kind: Kind
        public var before: String?
        public var after: String?
        public var range: Range<Int>?
    }

    public struct Result: Equatable, Sendable {
        public var changed: [Range<Int>]
        public var share: Double
        public var warnings: [Warning]
    }

    public static let lineShare = 0.5
    public static let unitLimit = 1_000

    public static func compare(original: String, rewrite: String, instructions: [String] = []) -> Result {
        Result(changed: [], share: 0, warnings: [])
    }

    public static func sameLanguage(_ first: String, _ second: String) -> Bool { false }
}
