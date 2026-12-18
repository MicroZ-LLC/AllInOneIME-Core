import Foundation

// AIConfig.JSONValue from and to JSON. Its reading is recursive, one call per level: it stops at
// `OutsideJSON.maximumDepth` (nil from a Foundation object, an error from a decoder), so that a value nested deep (in a
// config.json, an extension's manifest, a Wire frame) never overflows a worker thread's stack, whatever path its bytes
// took. Values made from what it read are as shallow, so writing one back recurses as little.

extension AIConfig.JSONValue {
    /// A value `JSONSerialization` made; nil when it holds anything else, or nests deeper than `OutsideJSON.maximumDepth`.
    init?(_ any: Any) {
        self.init(any, limit: OutsideJSON.maximumDepth)
    }

    /// The same, nested at most `limit` deep.
    init?(_ any: Any, limit: Int) {
        guard let value = Self.make(any, depth: 1, limit: limit) else { return nil }
        self = value
    }

    /// `data`, JSON from outside, read whole (`OutsideJSON.object`) as a value nested at most `limit` deep; nil when it
    /// isn't one.
    static func read(_ data: Data, limit: Int = OutsideJSON.maximumDepth) -> Self? {
        (try? OutsideJSON.object(with: data, limit: limit)).flatMap { Self($0, limit: limit) }
    }

    private static func make(_ any: Any, depth: Int, limit: Int) -> Self? {
        switch any {
        case is NSNull: return .null
        case let number as NSNumber:
            return number.isBoolean ? .bool(number.boolValue) : .number(number.doubleValue)
        case let string as String: return .string(string)
        case let array as [Any]:
            guard depth <= limit else { return nil }
            var items: [Self] = []
            for item in array {
                guard let value = make(item, depth: depth + 1, limit: limit) else { return nil }
                items.append(value)
            }
            return .array(items)
        case let object as [String: Any]:
            guard depth <= limit else { return nil }
            var fields: [String: Self] = [:]
            for (key, item) in object {
                guard let value = make(item, depth: depth + 1, limit: limit) else { return nil }
                fields[key] = value
            }
            return .object(fields)
        default: return nil
        }
    }
}

extension AIConfig.JSONValue: Encodable {
    /// As JSON: whole numbers without a fraction (as `Config` writes its counts), the rest as they are.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(value): try c.encode(value)
        case let .number(value): try Self.encode(number: value, into: &c)
        case let .string(value): try c.encode(value)
        case let .array(items): try c.encode(items)
        case let .object(fields): try c.encode(fields)
        }
    }

    static func encode(number value: Double, into c: inout SingleValueEncodingContainer) throws {
        if value == value.rounded(), abs(value) < 1e15 { try c.encode(Int64(value)) } else { try c.encode(value) }
    }
}

extension AIConfig.JSONValue: Decodable {
    /// Any JSON value, as it is (an entry a later version wrote, kept to be written back: `Config.unreadCustomCommands`).
    /// Deeper than `OutsideJSON.maximumDepth`: an error, as invalid JSON is. Containers are counted, as `isShallow` and
    /// `init?(_ any:)` count them: a scalar inside the deepest container taken is read, only an array or object is checked.
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let value = try? c.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? c.decode(Double.self) {
            self = .number(value)
        } else if let value = try? c.decode(String.self) {
            self = .string(value)
        } else {
            try OutsideJSON.checkDepth(of: decoder)
            if let items = try? c.decode([AIConfig.JSONValue].self) {
                self = .array(items)
            } else {
                self = .object(try c.decode([String: AIConfig.JSONValue].self))
            }
        }
    }
}
