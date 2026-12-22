import Foundation

public struct NamedGlyphs: Sendable {
    public struct Found: Equatable, Sendable {
        public var glyph: String
        public var name: String
        public var strong: Bool
    }

    public init(table: String, own: String) {}

    public func find(_ term: String) -> [Found] { [] }

    public static var loaded: NamedGlyphs? { nil }

    public static func load() {}
}
