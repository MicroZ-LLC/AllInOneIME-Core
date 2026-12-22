import Foundation

public struct OneAtInsert: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case glyph(name: String), capitals, grouped, date }
    public var text: String
    public var kind: Kind
    public var strong: Bool
    public var usageName: String
}

public enum OneAtInserts {
    public struct Query {
        public var text: String
        public var letters: String?
        public var composing: Bool
        public var chineseFirst: Bool
        public var traditional: Bool
        public var now: Date
        public var calendar: Calendar
        public var app: String?
        public var usage: CommandUsage
    }

    public static let limit = 4

    public static func rows(_ query: Query, glyphs: NamedGlyphs?) -> [OneAtInsert] { [] }
}
